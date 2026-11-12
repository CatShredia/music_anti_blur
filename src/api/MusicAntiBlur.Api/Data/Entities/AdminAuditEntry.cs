namespace MusicAntiBlur.Api.Data.Entities;

/// <summary>Запись журнала аудита: одна мутация администратора. Пишется в той же транзакции, что и сама мутация.</summary>
public sealed class AdminAuditEntry
{
    public const int MaxSummaryLength = 500;

    public Guid Id { get; set; }
    public DateTimeOffset At { get; set; }
    public Guid? AdminUserId { get; set; }
    public string Action { get; set; } = "";
    public string EntityType { get; set; } = "";
    public Guid? EntityId { get; set; }
    public string Summary { get; set; } = "";
    public string? RequestId { get; set; }

    public User? AdminUser { get; set; }
}
