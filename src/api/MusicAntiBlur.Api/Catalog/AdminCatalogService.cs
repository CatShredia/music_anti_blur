using MusicAntiBlur.Api.Audit;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Options;
using MusicAntiBlur.Api.Data;
using MusicAntiBlur.Api.Data.Entities;
using MusicAntiBlur.Api.Http;
using MusicAntiBlur.Api.Uploads;

namespace MusicAntiBlur.Api.Catalog;

public sealed partial class AdminCatalogService(AppDbContext db, CatalogService catalog, IOptions<CatalogOptions> options)
{
    private static readonly string[] InProgress = ["initiated", "uploading", "uploaded", "validating", "processing"];

    public async Task<IReadOnlyList<AdminTrackRowDto>> ListAlbumTracksAsync(
        Guid albumId, string? filter, string? sort, string? dir, CancellationToken ct)
    {
        var errors = CatalogValidation.NewErrors();
        var (f, s, desc) = ParseListOptions(filter, sort, dir, errors);
        // Без sort порядок прежний: по номеру трека.
        var byNumber = string.IsNullOrWhiteSpace(sort);
        CatalogValidation.ThrowIfAny(errors);
        if (!await db.Albums.AsNoTracking().AnyAsync(a => a.Id == albumId, ct))
        {
            throw NotFound();
        }

        var tracks = await db.Tracks.AsNoTracking()
            .Where(t => t.AlbumId == albumId)
            .OrderBy(t => t.TrackNumber)
            .ThenBy(t => t.Id)
            .Select(t => new { t.Id, t.Title, t.TrackNumber, t.DurationMs, t.Isrc, t.CreatedAt, t.UpdatedAt })
            .ToListAsync(ct);
        var ids = tracks.Select(t => t.Id).ToList();

        var uploads = await db.CatalogUploads.AsNoTracking()
            .Where(u => ids.Contains(u.TrackId) && u.Status != "cancelled" && u.Status != "deleting")
            .Select(u => new { u.TrackId, u.GenerationId, u.Status, u.CreatedAt })
            .ToListAsync(ct);
        var latest = uploads
            .GroupBy(u => u.TrackId)
            .ToDictionary(g => g.Key, g => g.OrderByDescending(u => u.CreatedAt).First());
        var generations = latest.Values.Select(u => u.GenerationId).ToList();
        var renditions = await db.TrackRenditions.AsNoTracking()
            .Where(r => generations.Contains(r.GenerationId))
            .Select(r => new { r.GenerationId, r.Status })
            .ToListAsync(ct);
        var byGeneration = renditions.GroupBy(r => r.GenerationId)
            .ToDictionary(g => g.Key, g => g.Select(r => r.Status).ToList());

        var rows = tracks.Select(t =>
        {
            if (!latest.TryGetValue(t.Id, out var upload))
            {
                return new AdminTrackRowDto(
                    t.Id, t.Title, t.TrackNumber, t.DurationMs, t.Isrc, "none", 0, 0, t.CreatedAt, t.UpdatedAt);
            }

            var statuses = byGeneration.GetValueOrDefault(upload.GenerationId) ?? [];
            return new AdminTrackRowDto(
                t.Id, t.Title, t.TrackNumber, t.DurationMs, t.Isrc,
                Summarize(upload.Status, statuses),
                statuses.Count(x => x == "ready"),
                statuses.Count, t.CreatedAt, t.UpdatedAt);
        }).ToList();

        if (f == "no_cover")
        {
            // Обложка у трека общая с альбомом.
            var album = await db.Albums.AsNoTracking().FirstAsync(a => a.Id == albumId, ct);
            if (!string.IsNullOrWhiteSpace(album.CoverObjectKey))
            {
                rows.Clear();
            }
        }
        else if (f == "no_genre")
        {
            var withGenre = await db.TrackGenres.AsNoTracking()
                .Where(g => ids.Contains(g.TrackId)).Select(g => g.TrackId).Distinct().ToListAsync(ct);
            rows = rows.Where(r => !withGenre.Contains(r.Id)).ToList();
        }
        else if (f == "no_source")
        {
            rows = rows.Where(r => r.Status == "none").ToList();
        }
        else if (f == "failed")
        {
            rows = rows.Where(r => r.Status == "failed").ToList();
        }

        if (byNumber)
        {
            return desc ? rows.OrderByDescending(r => r.TrackNumber).ToList() : rows;
        }

        IOrderedEnumerable<AdminTrackRowDto> sorted = (s, desc) switch
        {
            ("created", false) => rows.OrderBy(r => r.CreatedAt),
            ("created", true) => rows.OrderByDescending(r => r.CreatedAt),
            ("updated", false) => rows.OrderBy(r => r.UpdatedAt),
            ("updated", true) => rows.OrderByDescending(r => r.UpdatedAt),
            (_, true) => rows.OrderByDescending(r => r.Title, StringComparer.OrdinalIgnoreCase),
            _ => rows.OrderBy(r => r.Title, StringComparer.OrdinalIgnoreCase)
        };
        return sorted.ThenBy(r => r.TrackNumber).ToList();
    }

    /// <summary>none | processing | ready | failed — по последней не отменённой загрузке.</summary>
    public static string Summarize(string uploadStatus, IReadOnlyCollection<string> renditionStatuses)
    {
        if (uploadStatus == "failed" || renditionStatuses.Contains("failed"))
        {
            return "failed";
        }

        if (InProgress.Contains(uploadStatus) || renditionStatuses.Any(s => s is "pending" or "processing"))
        {
            return "processing";
        }

        return uploadStatus == "ready" ? "ready" : "processing";
    }

    public async Task DeleteTrackAsync(Guid id, CancellationToken ct)
    {
        var track = await db.Tracks.FirstOrDefaultAsync(t => t.Id == id, ct) ?? throw NotFound();
        var now = DateTimeOffset.UtcNow;
        track.DeletedAt = now;
        track.UpdatedAt = now;
        db.AuditAdmin("track.delete", "track", id, $"Moved track \"{track.Title}\" to trash.");
        await db.SaveChangesAsync(ct);
    }

    public async Task<TrackDetailDto> RestoreTrackAsync(Guid id, CancellationToken ct)
    {
        var track = await db.Tracks.IgnoreQueryFilters()
            .FirstOrDefaultAsync(t => t.Id == id && t.DeletedAt != null, ct) ?? throw NotFound();

        var errors = CatalogValidation.NewErrors();
        if (await db.Tracks.AnyAsync(t => t.AlbumId == track.AlbumId && t.TrackNumber == track.TrackNumber, ct))
        {
            CatalogValidation.Add(errors, "trackNumber", "taken");
        }

        if (track.Isrc is not null && await db.Tracks.AnyAsync(t => t.Isrc == track.Isrc, ct))
        {
            CatalogValidation.Add(errors, "isrc", "taken");
        }

        if (errors.Count > 0)
        {
            throw new ApiException(409, "restore_conflict", "Track number or ISRC is already used.", errors);
        }

        track.DeletedAt = null;
        track.UpdatedAt = DateTimeOffset.UtcNow;
        var album = await db.Albums.IgnoreQueryFilters().FirstAsync(a => a.Id == track.AlbumId, ct);
        var artist = await db.Artists.IgnoreQueryFilters().FirstAsync(a => a.Id == track.ArtistId, ct);
        album.DeletedAt = null;
        artist.DeletedAt = null;
        album.UpdatedAt = track.UpdatedAt;
        artist.UpdatedAt = track.UpdatedAt;
        db.AuditAdmin("track.restore", "track", id, $"Restored track \"{track.Title}\".");
        await db.SaveChangesAsync(ct);
        return await catalog.GetTrackAsync(id, Guid.Empty, ct);
    }

    public async Task<IReadOnlyList<DeletedTrackDto>> ListDeletedTracksAsync(CancellationToken ct)
    {
        var retention = TimeSpan.FromDays(Math.Max(1, options.Value.DeletedRetentionDays));
        var rows = await db.Tracks.IgnoreQueryFilters().AsNoTracking()
            .Where(t => t.DeletedAt != null)
            .OrderByDescending(t => t.DeletedAt)
            .Take(200)
            .Select(t => new
            {
                t.Id,
                t.Title,
                t.TrackNumber,
                ArtistId = t.Artist.Id,
                ArtistName = t.Artist.Name,
                AlbumId = t.Album.Id,
                AlbumTitle = t.Album.Title,
                DeletedAt = t.DeletedAt!.Value
            })
            .ToListAsync(ct);
        return rows.Select(r => new DeletedTrackDto(
            r.Id, r.Title, r.TrackNumber,
            new ArtistRefDto(r.ArtistId, r.ArtistName),
            new AlbumRefDto(r.AlbumId, r.AlbumTitle),
            r.DeletedAt, r.DeletedAt + retention)).ToList();
    }

    /// <summary>
    /// Удаляет альбом. Если в нём есть треки (в т.ч. из корзины), нужен <paramref name="cascade"/>:
    /// живые треки уходят в корзину, альбом скрывается и восстанавливается вместе с ними.
    /// Пустой альбом стирается сразу.
    /// </summary>
    public async Task DeleteAlbumAsync(Guid id, bool cascade, CancellationToken ct)
    {
        var album = await db.Albums.FirstOrDefaultAsync(a => a.Id == id, ct) ?? throw NotFound();
        var tracks = await db.Tracks.IgnoreQueryFilters().Where(t => t.AlbumId == id).ToListAsync(ct);
        var live = tracks.Where(t => t.DeletedAt == null).ToList();
        if (tracks.Count > 0 && !cascade)
        {
            throw HasDependents("Album still has tracks (including deleted ones kept for restore).", 0, live.Count);
        }

        if (tracks.Count == 0)
        {
            RemoveAlbumHard(album);
            db.AuditAdmin("album.delete", "album", id, $"Deleted empty album \"{album.Title}\".");
        }
        else
        {
            var now = DateTimeOffset.UtcNow;
            foreach (var t in live)
            {
                t.DeletedAt = now;
                t.UpdatedAt = now;
            }

            album.DeletedAt = now;
            album.UpdatedAt = now;
            db.AuditAdmin("album.delete", "album", id,
                $"Moved album \"{album.Title}\" with {live.Count} tracks to trash.");
        }

        await db.SaveChangesAsync(ct);
    }

    /// <summary>
    /// Удаляет исполнителя. Альбомы или треки требуют <paramref name="cascade"/>: всё, где есть треки, скрывается
    /// (треки в корзине, альбомы и исполнитель восстанавливаются вместе с ними), пустые альбомы стираются.
    /// </summary>
    public async Task DeleteArtistAsync(Guid id, bool cascade, CancellationToken ct)
    {
        var artist = await db.Artists.FirstOrDefaultAsync(a => a.Id == id, ct) ?? throw NotFound();
        var albums = await db.Albums.Where(a => a.ArtistId == id).ToListAsync(ct);
        var tracks = await db.Tracks.IgnoreQueryFilters().Where(t => t.ArtistId == id).ToListAsync(ct);
        var live = tracks.Where(t => t.DeletedAt == null).ToList();
        if ((albums.Count > 0 || tracks.Count > 0) && !cascade)
        {
            throw HasDependents("Artist still has albums or tracks.", albums.Count, live.Count);
        }

        var now = DateTimeOffset.UtcNow;
        foreach (var t in live)
        {
            t.DeletedAt = now;
            t.UpdatedAt = now;
        }

        var albumsWithTracks = tracks.Select(t => t.AlbumId).ToHashSet();
        foreach (var album in albums)
        {
            if (albumsWithTracks.Contains(album.Id))
            {
                album.DeletedAt = now;
            }
            else
            {
                RemoveAlbumHard(album);
            }
        }

        if (tracks.Count > 0)
        {
            artist.DeletedAt = now;
            artist.UpdatedAt = now;
            db.AuditAdmin("artist.delete", "artist", id,
                $"Moved artist \"{artist.Name}\" to trash with {albums.Count} albums and {live.Count} tracks.");
        }
        else
        {
            db.Artists.Remove(artist);
            db.AuditAdmin("artist.delete", "artist", id, $"Deleted artist \"{artist.Name}\" with {albums.Count} empty albums.");
        }

        await db.SaveChangesAsync(ct);
    }

    public async Task<IReadOnlyList<DeletedAlbumDto>> ListDeletedAlbumsAsync(CancellationToken ct)
    {
        var retention = TimeSpan.FromDays(Math.Max(1, options.Value.DeletedRetentionDays));
        var rows = await db.Albums.IgnoreQueryFilters().AsNoTracking()
            .Where(a => a.DeletedAt != null)
            .OrderByDescending(a => a.DeletedAt)
            .Take(200)
            .Select(a => new
            {
                a.Id,
                a.Title,
                ArtistId = a.Artist.Id,
                ArtistName = a.Artist.Name,
                DeletedAt = a.DeletedAt!.Value,
                TrackCount = db.Tracks.IgnoreQueryFilters().Count(t => t.AlbumId == a.Id && t.DeletedAt == a.DeletedAt)
            })
            .ToListAsync(ct);
        return rows.Select(r => new DeletedAlbumDto(
            r.Id, r.Title, new ArtistRefDto(r.ArtistId, r.ArtistName), r.TrackCount,
            r.DeletedAt, r.DeletedAt + retention)).ToList();
    }

    /// <summary>Возвращает альбом, его исполнителя и треки, удалённые вместе с альбомом.</summary>
    public async Task RestoreAlbumAsync(Guid id, CancellationToken ct)
    {
        var album = await db.Albums.IgnoreQueryFilters()
            .FirstOrDefaultAsync(a => a.Id == id && a.DeletedAt != null, ct) ?? throw NotFound();
        var tracks = await db.Tracks.IgnoreQueryFilters()
            .Where(t => t.AlbumId == id && t.DeletedAt == album.DeletedAt)
            .ToListAsync(ct);

        var errors = CatalogValidation.NewErrors();
        var numbers = await db.Tracks.Where(t => t.AlbumId == id).Select(t => t.TrackNumber).ToListAsync(ct);
        var isrcs = tracks.Where(t => t.Isrc != null).Select(t => t.Isrc!).ToList();
        if (tracks.Any(t => numbers.Contains(t.TrackNumber)))
        {
            CatalogValidation.Add(errors, "trackNumber", "taken");
        }

        if (isrcs.Count > 0 && await db.Tracks.AnyAsync(t => t.Isrc != null && isrcs.Contains(t.Isrc), ct))
        {
            CatalogValidation.Add(errors, "isrc", "taken");
        }

        if (errors.Count > 0)
        {
            throw new ApiException(409, "restore_conflict", "Track number or ISRC is already used.", errors);
        }

        var now = DateTimeOffset.UtcNow;
        foreach (var t in tracks)
        {
            t.DeletedAt = null;
            t.UpdatedAt = now;
        }

        album.DeletedAt = null;
        album.UpdatedAt = now;
        var artist = await db.Artists.IgnoreQueryFilters().FirstAsync(a => a.Id == album.ArtistId, ct);
        artist.DeletedAt = null;
        artist.UpdatedAt = now;
        db.AuditAdmin("album.restore", "album", id, $"Restored album \"{album.Title}\" with {tracks.Count} tracks.");
        await db.SaveChangesAsync(ct);
    }

    private void RemoveAlbumHard(Album album)
    {
        if (!string.IsNullOrWhiteSpace(album.CoverObjectKey))
        {
            ObjectDeletionQueue.Enqueue(db, album.CoverObjectKey, null);
        }

        db.Albums.Remove(album);
    }

    private static ApiException HasDependents(string message, int albums, int tracks) =>
        new(409, "has_dependents", message, extras: new Dictionary<string, object>
        {
            ["albums"] = albums,
            ["tracks"] = tracks
        });

    private static ApiException NotFound() => new(404, "not_found", "Not found.");
}
