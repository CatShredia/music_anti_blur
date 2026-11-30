using Microsoft.EntityFrameworkCore;
using MusicAntiBlur.Api.Audit;
using MusicAntiBlur.Api.Data.Entities;
using MusicAntiBlur.Api.Http;
using MusicAntiBlur.Api.Uploads;

namespace MusicAntiBlur.Api.Catalog;

/// <summary>Корзина: исполнители, восстановление каскада и окончательное удаление (purge).</summary>
public sealed partial class AdminCatalogService
{
    public async Task<IReadOnlyList<DeletedArtistDto>> ListDeletedArtistsAsync(CancellationToken ct)
    {
        var retention = TimeSpan.FromDays(Math.Max(1, options.Value.DeletedRetentionDays));
        var rows = await db.Artists.IgnoreQueryFilters().AsNoTracking()
            .Where(a => a.DeletedAt != null)
            .OrderByDescending(a => a.DeletedAt)
            .Take(200)
            .Select(a => new
            {
                a.Id,
                a.Name,
                DeletedAt = a.DeletedAt!.Value,
                AlbumCount = db.Albums.IgnoreQueryFilters().Count(x => x.ArtistId == a.Id && x.DeletedAt == a.DeletedAt),
                TrackCount = db.Tracks.IgnoreQueryFilters().Count(t => t.ArtistId == a.Id && t.DeletedAt == a.DeletedAt)
            })
            .ToListAsync(ct);
        return rows.Select(r => new DeletedArtistDto(
            r.Id, r.Name, r.AlbumCount, r.TrackCount, r.DeletedAt, r.DeletedAt + retention)).ToList();
    }

    /// <summary>Возвращает исполнителя и всё, что было удалено вместе с ним (альбомы и треки с тем же временем удаления).</summary>
    public async Task RestoreArtistAsync(Guid id, CancellationToken ct)
    {
        var artist = await db.Artists.IgnoreQueryFilters()
            .FirstOrDefaultAsync(a => a.Id == id && a.DeletedAt != null, ct) ?? throw NotFound();
        var albums = await db.Albums.IgnoreQueryFilters()
            .Where(a => a.ArtistId == id && a.DeletedAt == artist.DeletedAt).ToListAsync(ct);
        var tracks = await db.Tracks.IgnoreQueryFilters()
            .Where(t => t.ArtistId == id && t.DeletedAt == artist.DeletedAt).ToListAsync(ct);

        var isrcs = tracks.Where(t => t.Isrc != null).Select(t => t.Isrc!).ToList();
        if (isrcs.Count > 0 && await db.Tracks.AnyAsync(t => t.Isrc != null && isrcs.Contains(t.Isrc), ct))
        {
            var errors = CatalogValidation.NewErrors();
            CatalogValidation.Add(errors, "isrc", "taken");
            throw new ApiException(409, "restore_conflict", "Track number or ISRC is already used.", errors);
        }

        var now = DateTimeOffset.UtcNow;
        foreach (var t in tracks)
        {
            t.DeletedAt = null;
            t.UpdatedAt = now;
        }

        foreach (var a in albums)
        {
            a.DeletedAt = null;
            a.UpdatedAt = now;
        }

        artist.DeletedAt = null;
        artist.UpdatedAt = now;
        db.AuditAdmin("artist.restore", "artist", id,
            $"Restored artist \"{artist.Name}\" with {albums.Count} albums and {tracks.Count} tracks.");
        await db.SaveChangesAsync(ct);
    }

    /// <summary>Стирает трек из корзины насовсем; файлы уходят в очередь удаления S3.</summary>
    public async Task<PurgeResultDto> PurgeTrackAsync(Guid id, CancellationToken ct)
    {
        var track = await db.Tracks.IgnoreQueryFilters()
            .Include(t => t.Uploads).ThenInclude(u => u.Renditions)
            .FirstOrDefaultAsync(t => t.Id == id, ct) ?? throw NotFound();
        RequireDeleted(track.DeletedAt, "Track is not in trash.");

        QueueTrackObjects(track);
        db.Tracks.Remove(track);
        var removedTrackIds = new HashSet<Guid> { id };
        var albums = 0;
        var artists = 0;

        // Скрытые родители без треков не остаются в корзине пустыми.
        var album = await db.Albums.IgnoreQueryFilters().FirstOrDefaultAsync(a => a.Id == track.AlbumId, ct);
        var removedAlbumIds = new HashSet<Guid>();
        if (album is { DeletedAt: not null } &&
            !await db.Tracks.IgnoreQueryFilters().AnyAsync(t => t.AlbumId == album.Id && t.Id != id, ct))
        {
            RemoveAlbumHard(album);
            removedAlbumIds.Add(album.Id);
            albums++;
        }

        if (await OrphanArtistAsync(track.ArtistId, removedAlbumIds, removedTrackIds, ct) is { } artist)
        {
            db.Artists.Remove(artist);
            artists++;
        }

        db.AuditAdmin("track.purge", "track", id, $"Permanently deleted track \"{track.Title}\".");
        await db.SaveChangesAsync(ct);
        return new PurgeResultDto(artists, albums, 1);
    }

    /// <summary>Стирает альбом из корзины вместе со всеми его треками и обложкой.</summary>
    public async Task<PurgeResultDto> PurgeAlbumAsync(Guid id, CancellationToken ct)
    {
        var album = await db.Albums.IgnoreQueryFilters().FirstOrDefaultAsync(a => a.Id == id, ct) ?? throw NotFound();
        RequireDeleted(album.DeletedAt, "Album is not in trash.");
        var tracks = await db.Tracks.IgnoreQueryFilters()
            .Include(t => t.Uploads).ThenInclude(u => u.Renditions)
            .Where(t => t.AlbumId == id).ToListAsync(ct);

        foreach (var track in tracks)
        {
            QueueTrackObjects(track);
        }

        db.Tracks.RemoveRange(tracks);
        RemoveAlbumHard(album);
        var artists = 0;
        if (await OrphanArtistAsync(
                album.ArtistId, [id], tracks.Select(t => t.Id).ToHashSet(), ct) is { } artist)
        {
            db.Artists.Remove(artist);
            artists++;
        }

        db.AuditAdmin("album.purge", "album", id,
            $"Permanently deleted album \"{album.Title}\" with {tracks.Count} tracks.");
        await db.SaveChangesAsync(ct);
        return new PurgeResultDto(artists, 1, tracks.Count);
    }

    /// <summary>Стирает исполнителя из корзины со всеми его альбомами и треками.</summary>
    public async Task<PurgeResultDto> PurgeArtistAsync(Guid id, CancellationToken ct)
    {
        var artist = await db.Artists.IgnoreQueryFilters().FirstOrDefaultAsync(a => a.Id == id, ct) ?? throw NotFound();
        RequireDeleted(artist.DeletedAt, "Artist is not in trash.");
        var albums = await db.Albums.IgnoreQueryFilters().Where(a => a.ArtistId == id).ToListAsync(ct);
        var albumIds = albums.Select(a => a.Id).ToList();
        var tracks = await db.Tracks.IgnoreQueryFilters()
            .Include(t => t.Uploads).ThenInclude(u => u.Renditions)
            .Where(t => t.ArtistId == id || albumIds.Contains(t.AlbumId)).ToListAsync(ct);

        foreach (var track in tracks)
        {
            QueueTrackObjects(track);
        }

        db.Tracks.RemoveRange(tracks);
        foreach (var album in albums)
        {
            RemoveAlbumHard(album);
        }

        db.Artists.Remove(artist);
        db.AuditAdmin("artist.purge", "artist", id,
            $"Permanently deleted artist \"{artist.Name}\" with {albums.Count} albums and {tracks.Count} tracks.");
        await db.SaveChangesAsync(ct);
        return new PurgeResultDto(1, albums.Count, tracks.Count);
    }

    /// <summary>Исполнитель из корзины, у которого после удаления перечисленных объектов ничего не осталось.</summary>
    private async Task<Artist?> OrphanArtistAsync(
        Guid artistId, ICollection<Guid> removedAlbums, ICollection<Guid> removedTracks, CancellationToken ct)
    {
        var artist = await db.Artists.IgnoreQueryFilters().FirstOrDefaultAsync(a => a.Id == artistId, ct);
        if (artist is not { DeletedAt: not null })
        {
            return null;
        }

        var hasAlbums = await db.Albums.IgnoreQueryFilters()
            .AnyAsync(a => a.ArtistId == artistId && !removedAlbums.Contains(a.Id), ct);
        var hasTracks = await db.Tracks.IgnoreQueryFilters()
            .AnyAsync(t => t.ArtistId == artistId && !removedTracks.Contains(t.Id), ct);
        return hasAlbums || hasTracks ? null : artist;
    }

    private void QueueTrackObjects(Track track)
    {
        foreach (var upload in track.Uploads)
        {
            ObjectDeletionQueue.Enqueue(db, upload.SourceBucketKey, null);
            foreach (var rendition in upload.Renditions.Where(r => r.BucketKey != null))
            {
                ObjectDeletionQueue.Enqueue(db, rendition.BucketKey!, null);
            }
        }
    }

    private static void RequireDeleted(DateTimeOffset? deletedAt, string message)
    {
        if (deletedAt is null)
        {
            throw new ApiException(409, "not_deleted", message);
        }
    }
}
