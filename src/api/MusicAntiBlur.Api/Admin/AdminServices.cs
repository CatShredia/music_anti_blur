using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Options;
using MusicAntiBlur.Api.Audit;
using MusicAntiBlur.Api.Catalog;
using MusicAntiBlur.Api.Data;
using MusicAntiBlur.Api.Http;
using MusicAntiBlur.Api.Uploads;

namespace MusicAntiBlur.Api.Admin;

public sealed record AuditEntryDto(
    Guid Id,
    DateTimeOffset At,
    Guid? AdminUserId,
    string? AdminName,
    string Action,
    string EntityType,
    Guid? EntityId,
    string Summary,
    string? RequestId,
    string? AdminAvatarUrl = null,
    string? AdminAvatarColor = null);

public sealed record AdminUserDto(
    Guid Id,
    string? Login,
    string? Email,
    string Role,
    DateTimeOffset CreatedAt,
    DateTimeOffset? LastLoginAt,
    QuotaDto Quota,
    bool QuotaOverridden,
    string? AvatarUrl = null,
    string? AvatarColor = null);

public sealed record AttentionDto(
    int TracksWithoutSource,
    int TracksFailed,
    int RenditionsFailed,
    int RenditionsStuck,
    int AlbumsWithoutCover,
    int AlbumsWithoutGenre,
    int TrashPurgeSoon);

public sealed record CatalogTotalsDto(int Artists, int Albums, int Tracks, int Trash);

public sealed record UserStatsDto(int Total, int Active30d, int WithPrivateUploads, int NearQuota);

public sealed record AdminStatsDto(AttentionDto Attention, CatalogTotalsDto Totals, UserStatsDto Users);

public sealed class AdminAuditService(AppDbContext db, Auth.AvatarService? avatars = null)
{
    public const int DefaultLimit = 50;
    public const int MaxLimit = 200;

    public async Task<PageDto<AuditEntryDto>> ListAsync(
        string? entityType, Guid? entityId, Guid? adminId, string? cursor, int? limit, CancellationToken ct)
    {
        var errors = CatalogValidation.NewErrors();
        var take = limit ?? DefaultLimit;
        if (take is < 1 or > MaxLimit)
        {
            CatalogValidation.Add(errors, "limit", "out_of_range");
        }

        var offset = AdminCatalogService.DecodeOffset(cursor, errors);
        CatalogValidation.ThrowIfAny(errors);

        var query = db.AdminAuditEntries.AsNoTracking().AsQueryable();
        if (!string.IsNullOrWhiteSpace(entityType))
        {
            var type = entityType.Trim().ToLowerInvariant();
            query = query.Where(e => e.EntityType == type);
        }

        if (entityId is { } eid)
        {
            query = query.Where(e => e.EntityId == eid);
        }

        if (adminId is { } aid)
        {
            query = query.Where(e => e.AdminUserId == aid);
        }

        var rows = await query
            .OrderByDescending(e => e.At).ThenByDescending(e => e.Id)
            .Skip(offset).Take(take + 1)
            .Select(e => new
            {
                e.Id, e.At, e.AdminUserId, e.Action, e.EntityType, e.EntityId, e.Summary, e.RequestId,
                Login = e.AdminUser != null ? e.AdminUser.Login : null,
                Email = e.AdminUser != null ? e.AdminUser.Email : null,
                AvatarKey = e.AdminUser != null ? e.AdminUser.AvatarObjectKey : null,
                AvatarColor = e.AdminUser != null ? e.AdminUser.AvatarColor : null
            })
            .ToListAsync(ct);
        var items = rows.Take(take)
            .Select(e => new AuditEntryDto(
                e.Id, e.At, e.AdminUserId, e.Login ?? e.Email, e.Action, e.EntityType, e.EntityId, e.Summary, e.RequestId,
                avatars?.Url(e.AvatarKey), e.AvatarColor))
            .ToList();
        return new PageDto<AuditEntryDto>(items, rows.Count > take ? AdminCatalogService.EncodeOffset(offset + take) : null);
    }
}

public sealed class AdminUsersService(AppDbContext db, QuotaService quota, Auth.AvatarService? avatars = null)
{
    public async Task<PageDto<AdminUserDto>> ListAsync(string? q, string? cursor, int? limit, CancellationToken ct)
    {
        var errors = CatalogValidation.NewErrors();
        var take = CatalogValidation.ParseLimit(limit, errors);
        var offset = AdminCatalogService.DecodeOffset(cursor, errors);
        CatalogValidation.ThrowIfAny(errors);

        var query = db.Users.AsNoTracking().AsQueryable();
        var needle = q?.Trim().ToLowerInvariant();
        if (!string.IsNullOrEmpty(needle))
        {
            query = query.Where(u =>
                (u.Email != null && u.Email.ToLower().Contains(needle)) ||
                (u.Login != null && u.Login.ToLower().Contains(needle)));
        }

        var rows = await query
            .OrderBy(u => u.Email ?? u.Login).ThenBy(u => u.Id)
            .Skip(offset).Take(take + 1)
            .Select(u => new { u.Id, u.Login, u.Email, u.Role, u.CreatedAt, u.AvatarObjectKey, u.AvatarColor })
            .ToListAsync(ct);
        var page = rows.Take(take).ToList();
        var ids = page.Select(r => r.Id).ToList();

        var lastLogins = await db.LoginEvents.AsNoTracking()
            .Where(e => ids.Contains(e.UserId) && e.Result == "success")
            .GroupBy(e => e.UserId)
            .Select(g => new { g.Key, At = g.Max(e => e.At) })
            .ToDictionaryAsync(x => x.Key, x => x.At, ct);
        var overridden = await db.UserQuotas.AsNoTracking()
            .Where(x => ids.Contains(x.UserId)).Select(x => x.UserId).ToListAsync(ct);

        var items = new List<AdminUserDto>();
        foreach (var r in page)
        {
            items.Add(new AdminUserDto(
                r.Id, r.Login, r.Email, r.Role, r.CreatedAt,
                lastLogins.TryGetValue(r.Id, out var at) ? at : null,
                await quota.GetUsageAsync(r.Id, ct),
                overridden.Contains(r.Id),
                avatars?.Url(r.AvatarObjectKey), r.AvatarColor));
        }

        return new PageDto<AdminUserDto>(items, rows.Count > take ? AdminCatalogService.EncodeOffset(offset + take) : null);
    }
}

public sealed class AdminStatsService(AppDbContext db, QuotaService quota, IOptions<CatalogOptions> options)
{
    public static readonly TimeSpan StuckAfter = TimeSpan.FromMinutes(30);
    public static readonly TimeSpan PurgeSoon = TimeSpan.FromDays(7);
    public static readonly TimeSpan ActiveWindow = TimeSpan.FromDays(30);
    public const double NearQuotaRatio = 0.9;

    private static readonly string[] DeadUploadStatuses = ["cancelled", "deleting"];

    public async Task<AdminStatsDto> GetAsync(CancellationToken ct)
    {
        var now = DateTimeOffset.UtcNow;
        var retention = TimeSpan.FromDays(Math.Max(1, options.Value.DeletedRetentionDays));
        var soon = now - retention + PurgeSoon;

        var tracksWithoutSource = await db.Tracks.AsNoTracking().CountAsync(t =>
            !db.CatalogUploads.Any(u => u.TrackId == t.Id && !DeadUploadStatuses.Contains(u.Status)), ct);
        var tracksFailed = await db.Tracks.AsNoTracking().CountAsync(t =>
            db.CatalogUploads.Any(u => u.TrackId == t.Id && !DeadUploadStatuses.Contains(u.Status) &&
                                       (u.Status == "failed" || u.Renditions.Any(r => r.Status == "failed")) &&
                                       !db.CatalogUploads.Any(n => n.TrackId == t.Id &&
                                                                   !DeadUploadStatuses.Contains(n.Status) &&
                                                                   n.CreatedAt > u.CreatedAt)), ct);
        var renditionsFailed = await db.TrackRenditions.AsNoTracking()
            .CountAsync(r => r.Status == "failed" && db.Tracks.Any(t => t.Id == r.TrackId), ct);
        var stuckBefore = now - StuckAfter;
        var renditionsStuck = await db.TrackRenditions.AsNoTracking()
            .CountAsync(r => (r.Status == "pending" || r.Status == "processing") &&
                             r.UpdatedAt < stuckBefore && db.Tracks.Any(t => t.Id == r.TrackId), ct);
        var albumsWithoutCover = await db.Albums.AsNoTracking()
            .CountAsync(a => a.CoverObjectKey == null || a.CoverObjectKey == "", ct);
        var albumsWithoutGenre = await db.Albums.AsNoTracking()
            .CountAsync(a => !db.AlbumGenres.Any(g => g.AlbumId == a.Id), ct);

        var trashTracks = await db.Tracks.IgnoreQueryFilters().CountAsync(t => t.DeletedAt != null, ct);
        var trashAlbums = await db.Albums.IgnoreQueryFilters().CountAsync(a => a.DeletedAt != null, ct);
        var trashArtists = await db.Artists.IgnoreQueryFilters().CountAsync(a => a.DeletedAt != null, ct);
        var purgeSoon =
            await db.Tracks.IgnoreQueryFilters().CountAsync(t => t.DeletedAt != null && t.DeletedAt < soon, ct) +
            await db.Albums.IgnoreQueryFilters().CountAsync(a => a.DeletedAt != null && a.DeletedAt < soon, ct) +
            await db.Artists.IgnoreQueryFilters().CountAsync(a => a.DeletedAt != null && a.DeletedAt < soon, ct);

        var totals = new CatalogTotalsDto(
            await db.Artists.CountAsync(ct),
            await db.Albums.CountAsync(ct),
            await db.Tracks.CountAsync(ct),
            trashTracks + trashAlbums + trashArtists);

        var activeSince = now - ActiveWindow;
        var active = await db.LoginEvents.AsNoTracking()
            .Where(e => e.Result == "success" && e.At > activeSince)
            .Select(e => e.UserId).Distinct().CountAsync(ct);
        var uploaders = await db.UserPrivateUploads.AsNoTracking()
            .Where(u => u.IsActive).Select(u => u.UserId).Distinct().ToListAsync(ct);
        var near = 0;
        foreach (var userId in uploaders)
        {
            var usage = await quota.GetUsageAsync(userId, ct);
            if (usage.UsedBytes >= usage.MaxBytes * NearQuotaRatio || usage.UsedFiles >= usage.MaxFiles * NearQuotaRatio)
            {
                near++;
            }
        }

        return new AdminStatsDto(
            new AttentionDto(
                tracksWithoutSource, tracksFailed, renditionsFailed, renditionsStuck,
                albumsWithoutCover, albumsWithoutGenre, purgeSoon),
            totals,
            new UserStatsDto(await db.Users.CountAsync(ct), active, uploaders.Count, near));
    }
}

public static class AdminEndpoints
{
    public static void MapAdminEndpoints(this WebApplication app)
    {
        var admin = app.MapGroup("/api/v1/admin").RequireAuthorization(policy => policy.RequireRole("admin"))
            .WithAdminAudit();

        admin.MapGet("/audit", async (
            string? entityType, Guid? entityId, Guid? adminId, string? cursor, int? limit,
            AdminAuditService svc, CancellationToken ct) =>
            Results.Ok(await svc.ListAsync(entityType, entityId, adminId, cursor, limit, ct)));

        admin.MapGet("/stats", async (AdminStatsService svc, CancellationToken ct) =>
            Results.Ok(await svc.GetAsync(ct)));

        admin.MapGet("/users", async (string? q, string? cursor, int? limit, AdminUsersService svc, CancellationToken ct) =>
            Results.Ok(await svc.ListAsync(q, cursor, limit, ct)));
    }
}
