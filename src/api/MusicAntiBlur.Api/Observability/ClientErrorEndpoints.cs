using System.Security.Claims;
using System.Text.RegularExpressions;
using MusicAntiBlur.Api.Http;
using MusicAntiBlur.Api.RateLimiting;

namespace MusicAntiBlur.Api.Observability;

/// <summary>Отчёт клиента (приложение или админка) о непойманном исключении.</summary>
public sealed record ClientErrorReport(
    string? App,
    string? Source,
    string? Message,
    string? Stack,
    string? Platform,
    string? Route,
    string? RequestId);

/// <summary>Нормализованный отчёт: обрезанные поля, известные значения app/source, без секретов.</summary>
public sealed record ClientErrorEntry(
    string App,
    string Source,
    string Message,
    string Stack,
    string Platform,
    string Route,
    string RequestId);

public static partial class ClientErrorEndpoints
{
    public const int MaxMessage = 1000;
    public const int MaxStack = 8000;
    public const int MaxShort = 200;
    public const int PerMinuteLimit = 30;

    private static readonly HashSet<string> Apps = ["app", "admin"];
    private static readonly HashSet<string> Sources = ["flutter", "platform", "zone", "widget"];

    public static IEndpointRouteBuilder MapClientErrorEndpoints(this IEndpointRouteBuilder app)
    {
        app.MapPost("/api/v1/client-errors", async (
            ClientErrorReport report,
            HttpContext http,
            RedisRateLimiter limiter,
            ILoggerFactory loggers,
            CancellationToken ct) =>
        {
            var ip = http.Connection.RemoteIpAddress?.ToString() ?? "unknown";
            await limiter.HitAsync($"rl:client-error:{ip}", PerMinuteLimit, TimeSpan.FromMinutes(1), ct);

            var entry = Normalize(report)
                ?? throw new ApiException(400, "validation_failed", "Message is required.",
                    new Dictionary<string, string[]> { ["message"] = ["required"] });

            var userId = http.User.FindFirstValue(ClaimTypes.NameIdentifier) ?? http.User.FindFirstValue("sub");
            AppMetrics.ClientErrorReported(entry.App, entry.Source);
            loggers.CreateLogger("MusicAntiBlur.ClientErrors").LogWarning(
                "Client error app={ClientApp} source={ClientSource} platform={ClientPlatform} route={ClientRoute} user={ClientUser} clientRequestId={ClientRequestId}: {ClientMessage}\n{ClientStack}",
                entry.App, entry.Source, entry.Platform, entry.Route, userId ?? "-", entry.RequestId, entry.Message, entry.Stack);
            return Results.Accepted();
        }).AllowAnonymous();
        return app;
    }

    /// <summary>Проверяет и чистит отчёт; <c>null</c>, если нет сообщения.</summary>
    public static ClientErrorEntry? Normalize(ClientErrorReport r)
    {
        var message = Clean(r.Message, MaxMessage);
        if (message.Length == 0)
        {
            return null;
        }

        var app = (r.App ?? "").Trim().ToLowerInvariant();
        var source = (r.Source ?? "").Trim().ToLowerInvariant();
        return new ClientErrorEntry(
            Apps.Contains(app) ? app : "unknown",
            Sources.Contains(source) ? source : "unknown",
            message,
            Clean(r.Stack, MaxStack, keepNewLines: true),
            Clean(r.Platform, MaxShort),
            Clean(r.Route, MaxShort),
            Clean(r.RequestId, MaxShort));
    }

    private static string Clean(string? value, int max, bool keepNewLines = false)
    {
        if (string.IsNullOrWhiteSpace(value))
        {
            return "";
        }

        var text = Secrets().Replace(value.Trim(), "$1[redacted]");
        text = keepNewLines ? ControlKeepNl().Replace(text, " ") : Control().Replace(text, " ");
        return text.Length > max ? text[..max] + "…" : text;
    }

    // Токены могут попасть в текст исключения (URL с access_token, заголовок Authorization).
    [GeneratedRegex(@"(Bearer\s+|access_token=|refresh_token=|token=|password=|X-Amz-Signature=)[^\s&""']+", RegexOptions.IgnoreCase)]
    private static partial Regex Secrets();

    [GeneratedRegex(@"[\x00-\x1F\x7F]")]
    private static partial Regex Control();

    [GeneratedRegex(@"[\x00-\x09\x0B-\x1F\x7F]")]
    private static partial Regex ControlKeepNl();
}
