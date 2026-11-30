using System.Security.Claims;
using MusicAntiBlur.Api.Data;
using MusicAntiBlur.Api.Data.Entities;
using MusicAntiBlur.Api.Http;

namespace MusicAntiBlur.Api.Audit;

/// <summary>Автор текущей админской операции: берётся из JWT и заголовка запроса.</summary>
public sealed record AdminAuditActor(Guid? AdminUserId, string? RequestId);

public static class AdminAudit
{
    public const int RetentionDays = 365;

    /// <summary>
    /// Добавляет запись в контекст без сохранения: она уйдёт в БД тем же <c>SaveChanges</c>, что и мутация.
    /// </summary>
    public static void AuditAdmin(this AppDbContext db, string action, string entityType, Guid? entityId, string summary)
    {
        var text = summary.Length > AdminAuditEntry.MaxSummaryLength
            ? summary[..(AdminAuditEntry.MaxSummaryLength - 1)] + "…"
            : summary;
        db.AdminAuditEntries.Add(new AdminAuditEntry
        {
            Id = Guid.NewGuid(),
            At = DateTimeOffset.UtcNow,
            AdminUserId = db.AuditActor?.AdminUserId,
            Action = action,
            EntityType = entityType,
            EntityId = entityId,
            Summary = text,
            RequestId = db.AuditActor?.RequestId
        });
    }

    /// <summary>Фильтр группы /admin: запоминает админа и RequestId в контексте БД запроса.</summary>
    public static RouteGroupBuilder WithAdminAudit(this RouteGroupBuilder group)
    {
        group.AddEndpointFilter(async (ctx, next) =>
        {
            var http = ctx.HttpContext;
            var raw = http.User.FindFirstValue(ClaimTypes.NameIdentifier) ?? http.User.FindFirstValue("sub");
            Guid? adminId = raw is not null && Guid.TryParse(raw, out var id) ? id : null;
            var requestId = http.Items[RequestIdMiddleware.ItemKey] as string;
            http.RequestServices.GetRequiredService<AppDbContext>().AuditActor =
                new AdminAuditActor(adminId, requestId);
            return await next(ctx);
        });
        return group;
    }
}
