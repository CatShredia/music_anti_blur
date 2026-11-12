using System.Linq.Expressions;
using System.Text;
using Microsoft.EntityFrameworkCore;
using MusicAntiBlur.Api.Data.Entities;

namespace MusicAntiBlur.Api.Catalog;

/// <summary>Админские списки исполнителей и альбомов: счётчики, фильтры, сортировка, зависимости.</summary>
public sealed partial class AdminCatalogService
{
    public static readonly string[] Filters = ["no_source", "failed", "no_cover", "no_genre"];
    public static readonly string[] Sorts = ["name", "created", "updated"];

    private static readonly string[] DeadUploadStatuses = ["cancelled", "deleting"];

    // Трек без источника: нет ни одной живой (не отменённой) загрузки. Совпадает со статусом none в строке трека.
    private Expression<Func<Track, bool>> NoSourceTrack => t =>
        !db.CatalogUploads.Any(u => u.TrackId == t.Id && !DeadUploadStatuses.Contains(u.Status));

    // Трек с ошибкой: последняя живая загрузка упала или у неё есть упавшая рендиция.
    private Expression<Func<Track, bool>> FailedTrack => t =>
        db.CatalogUploads.Any(u => u.TrackId == t.Id && !DeadUploadStatuses.Contains(u.Status) &&
                                   (u.Status == "failed" || u.Renditions.Any(r => r.Status == "failed")) &&
                                   !db.CatalogUploads.Any(n => n.TrackId == t.Id &&
                                                               !DeadUploadStatuses.Contains(n.Status) &&
                                                               n.CreatedAt > u.CreatedAt));

    public async Task<PageDto<AdminArtistListItemDto>> ListArtistsAsync(
        string? q, string? filter, string? sort, string? dir, string? cursor, int? limit, CancellationToken ct)
    {
        var errors = CatalogValidation.NewErrors();
        var take = CatalogValidation.ParseLimit(limit, errors);
        var (f, s, desc) = ParseListOptions(filter, sort, dir, errors);
        var offset = DecodeOffset(cursor, errors);
        CatalogValidation.ThrowIfAny(errors);

        var query = db.Artists.AsNoTracking().AsQueryable();
        if (NormalizeQuery(q) is { } needle)
        {
            query = query.Where(a => a.Name.ToLower().Contains(needle));
        }

        query = f switch
        {
            "no_cover" => query.Where(a => !db.Albums.Any(x => x.ArtistId == a.Id && x.CoverObjectKey != null && x.CoverObjectKey != "")),
            "no_genre" => query.Where(a => !db.AlbumGenres.Any(g => g.Album.ArtistId == a.Id)),
            "no_source" => query.Where(a => db.Tracks.Where(NoSourceTrack).Any(t => t.ArtistId == a.Id)),
            "failed" => query.Where(a => db.Tracks.Where(FailedTrack).Any(t => t.ArtistId == a.Id)),
            _ => query
        };

        var ordered = (s, desc) switch
        {
            ("created", false) => query.OrderBy(a => a.CreatedAt),
            ("created", true) => query.OrderByDescending(a => a.CreatedAt),
            ("updated", false) => query.OrderBy(a => a.UpdatedAt),
            ("updated", true) => query.OrderByDescending(a => a.UpdatedAt),
            (_, true) => query.OrderByDescending(a => a.SortName),
            _ => query.OrderBy(a => a.SortName)
        };
        var rows = await ordered.ThenBy(a => a.Id)
            .Skip(offset).Take(take + 1)
            .Select(a => new { a.Id, a.Name, a.CreatedAt, a.UpdatedAt })
            .ToListAsync(ct);
        var pageRows = rows.Take(take).ToList();
        var ids = pageRows.Select(r => r.Id).ToList();

        var albumCounts = await db.Albums.AsNoTracking().Where(a => ids.Contains(a.ArtistId))
            .GroupBy(a => a.ArtistId).Select(g => new { Id = g.Key, N = g.Count() })
            .ToDictionaryAsync(x => x.Id, x => x.N, ct);
        var trackCounts = await db.Tracks.AsNoTracking().Where(t => ids.Contains(t.ArtistId))
            .GroupBy(t => t.ArtistId).Select(g => new { Id = g.Key, N = g.Count() })
            .ToDictionaryAsync(x => x.Id, x => x.N, ct);
        var covers = await ArtistCoverKeysAsync(ids, ct);

        var items = pageRows.Select(r =>
        {
            var (url, expires) = Sign(covers.GetValueOrDefault(r.Id));
            return new AdminArtistListItemDto(
                r.Id, r.Name, url, expires,
                albumCounts.GetValueOrDefault(r.Id), trackCounts.GetValueOrDefault(r.Id),
                r.CreatedAt, r.UpdatedAt);
        }).ToList();
        return new PageDto<AdminArtistListItemDto>(items, rows.Count > take ? EncodeOffset(offset + take) : null);
    }

    public async Task<AdminArtistDetailDto> GetArtistAsync(Guid id, CancellationToken ct)
    {
        var artist = await db.Artists.AsNoTracking().FirstOrDefaultAsync(a => a.Id == id, ct) ?? throw NotFound();
        var albums = await db.Albums.AsNoTracking().Where(a => a.ArtistId == id)
            .OrderBy(a => a.Year).ThenBy(a => a.Title).ThenBy(a => a.Id)
            .Select(a => new { a.Id, a.Title, a.Year, a.CoverObjectKey })
            .ToListAsync(ct);
        var trackCount = await db.Tracks.AsNoTracking().CountAsync(t => t.ArtistId == id, ct);
        var covers = await ArtistCoverKeysAsync([id], ct);
        var (url, expires) = Sign(covers.GetValueOrDefault(id));
        return new AdminArtistDetailDto(
            artist.Id, artist.Name, url, expires,
            albums.Select(a =>
            {
                var (cu, ce) = Sign(a.CoverObjectKey);
                return new ArtistAlbumItemDto(a.Id, a.Title, a.Year, a.CoverObjectKey, cu, ce);
            }).ToList(),
            albums.Count, trackCount, artist.CreatedAt, artist.UpdatedAt);
    }

    public async Task<DependentsDto> ArtistDependentsAsync(Guid id, CancellationToken ct)
    {
        if (!await db.Artists.AsNoTracking().AnyAsync(a => a.Id == id, ct))
        {
            throw NotFound();
        }

        return new DependentsDto(
            await db.Albums.CountAsync(a => a.ArtistId == id, ct),
            await db.Tracks.CountAsync(t => t.ArtistId == id, ct));
    }

    public async Task<DependentsDto> AlbumDependentsAsync(Guid id, CancellationToken ct)
    {
        if (!await db.Albums.AsNoTracking().AnyAsync(a => a.Id == id, ct))
        {
            throw NotFound();
        }

        return new DependentsDto(0, await db.Tracks.CountAsync(t => t.AlbumId == id, ct));
    }

    public async Task<PageDto<AdminAlbumListItemDto>> ListAlbumsAsync(
        Guid? artistId, string? q, string? filter, string? sort, string? dir, string? cursor, int? limit,
        CancellationToken ct)
    {
        var errors = CatalogValidation.NewErrors();
        var take = CatalogValidation.ParseLimit(limit, errors);
        var (f, s, desc) = ParseListOptions(filter, sort, dir, errors);
        var offset = DecodeOffset(cursor, errors);
        CatalogValidation.ThrowIfAny(errors);

        var query = db.Albums.AsNoTracking().AsQueryable();
        if (artistId is { } aid)
        {
            query = query.Where(a => a.ArtistId == aid);
        }

        if (NormalizeQuery(q) is { } needle)
        {
            query = query.Where(a => a.Title.ToLower().Contains(needle));
        }

        query = f switch
        {
            "no_cover" => query.Where(a => a.CoverObjectKey == null || a.CoverObjectKey == ""),
            "no_genre" => query.Where(a => !db.AlbumGenres.Any(g => g.AlbumId == a.Id)),
            "no_source" => query.Where(a => db.Tracks.Where(NoSourceTrack).Any(t => t.AlbumId == a.Id)),
            "failed" => query.Where(a => db.Tracks.Where(FailedTrack).Any(t => t.AlbumId == a.Id)),
            _ => query
        };

        var ordered = (s, desc) switch
        {
            ("created", false) => query.OrderBy(a => a.CreatedAt),
            ("created", true) => query.OrderByDescending(a => a.CreatedAt),
            ("updated", false) => query.OrderBy(a => a.UpdatedAt),
            ("updated", true) => query.OrderByDescending(a => a.UpdatedAt),
            (_, true) => query.OrderByDescending(a => a.Title),
            _ => query.OrderBy(a => a.Title)
        };
        var rows = await ordered.ThenBy(a => a.Id)
            .Skip(offset).Take(take + 1)
            .Select(a => new
            {
                a.Id, a.Title, a.Year, a.CoverObjectKey, a.CreatedAt, a.UpdatedAt,
                ArtistId = a.Artist.Id, ArtistName = a.Artist.Name
            })
            .ToListAsync(ct);
        var pageRows = rows.Take(take).ToList();
        var ids = pageRows.Select(r => r.Id).ToList();
        var trackCounts = await db.Tracks.AsNoTracking().Where(t => ids.Contains(t.AlbumId))
            .GroupBy(t => t.AlbumId).Select(g => new { Id = g.Key, N = g.Count() })
            .ToDictionaryAsync(x => x.Id, x => x.N, ct);

        var items = pageRows.Select(r =>
        {
            var (url, expires) = Sign(r.CoverObjectKey);
            return new AdminAlbumListItemDto(
                r.Id, r.Title, r.Year, url, expires, new ArtistRefDto(r.ArtistId, r.ArtistName),
                trackCounts.GetValueOrDefault(r.Id), r.CreatedAt, r.UpdatedAt);
        }).ToList();
        return new PageDto<AdminAlbumListItemDto>(items, rows.Count > take ? EncodeOffset(offset + take) : null);
    }

    /// <summary>Обложка исполнителя в админке: у самого свежего альбома, у которого она есть.</summary>
    private async Task<Dictionary<Guid, string?>> ArtistCoverKeysAsync(IReadOnlyList<Guid> artistIds, CancellationToken ct)
    {
        var albums = await db.Albums.AsNoTracking()
            .Where(a => artistIds.Contains(a.ArtistId) && a.CoverObjectKey != null && a.CoverObjectKey != "")
            .Select(a => new { a.ArtistId, a.CoverObjectKey, a.Year, a.Title })
            .ToListAsync(ct);
        return artistIds.ToDictionary(
            id => id,
            id => albums.Where(a => a.ArtistId == id)
                .OrderByDescending(a => a.Year ?? 0).ThenBy(a => a.Title)
                .Select(a => a.CoverObjectKey).FirstOrDefault());
    }

    private (string? Url, DateTimeOffset? ExpiresAt) Sign(string? key) =>
        string.IsNullOrWhiteSpace(key) || catalog is null ? (null, null) : catalog.SignCover(key);

    private static string? NormalizeQuery(string? q)
    {
        var text = q?.Trim().ToLowerInvariant();
        return string.IsNullOrEmpty(text) ? null : text;
    }

    internal static (string? Filter, string Sort, bool Desc) ParseListOptions(
        string? filter, string? sort, string? dir, Dictionary<string, string[]> errors)
    {
        var f = string.IsNullOrWhiteSpace(filter) ? null : filter.Trim().ToLowerInvariant();
        if (f is not null && !Filters.Contains(f))
        {
            CatalogValidation.Add(errors, "filter", "invalid");
        }

        var s = string.IsNullOrWhiteSpace(sort) ? "name" : sort.Trim().ToLowerInvariant();
        if (!Sorts.Contains(s))
        {
            CatalogValidation.Add(errors, "sort", "invalid");
        }

        var d = string.IsNullOrWhiteSpace(dir) ? null : dir.Trim().ToLowerInvariant();
        if (d is not null and not ("asc" or "desc"))
        {
            CatalogValidation.Add(errors, "dir", "invalid");
        }

        // По умолчанию имя идёт по возрастанию, даты от новых к старым.
        return (f, s, d is null ? s != "name" : d == "desc");
    }

    internal static string EncodeOffset(int offset) =>
        Convert.ToBase64String(Encoding.UTF8.GetBytes($"o:{offset}")).TrimEnd('=').Replace('+', '-').Replace('/', '_');

    internal static int DecodeOffset(string? cursor, Dictionary<string, string[]> errors)
    {
        if (string.IsNullOrWhiteSpace(cursor))
        {
            return 0;
        }

        try
        {
            var padded = cursor.Replace('-', '+').Replace('_', '/');
            padded = padded.PadRight(padded.Length + (4 - padded.Length % 4) % 4, '=');
            var text = Encoding.UTF8.GetString(Convert.FromBase64String(padded));
            if (text.StartsWith("o:") && int.TryParse(text[2..], out var n) && n >= 0)
            {
                return n;
            }
        }
        catch (FormatException)
        {
        }

        CatalogValidation.Add(errors, "cursor", "invalid");
        return 0;
    }
}
