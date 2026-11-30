namespace MusicAntiBlur.Api.Data.Entities;

public sealed class User
{
    public Guid Id { get; set; }
    public string? Login { get; set; }
    public string? Email { get; set; }
    public DateTimeOffset? EmailVerifiedAt { get; set; }
    public string PasswordHash { get; set; } = "";
    public string Role { get; set; } = "user";
    /// <summary>Цвет фона аватара-заглушки (hex из <c>AvatarPalette</c>).</summary>
    public string AvatarColor { get; set; } = "";
    /// <summary>Ключ объекта загруженного аватара; null — показывается буква на цветном фоне.</summary>
    public string? AvatarObjectKey { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
    public DateTimeOffset UpdatedAt { get; set; }

    public UserSettings? Settings { get; set; }
    public PlaybackState? PlaybackState { get; set; }
    public ICollection<RefreshToken> RefreshTokens { get; set; } = new List<RefreshToken>();
    public ICollection<PasswordResetToken> PasswordResetTokens { get; set; } = new List<PasswordResetToken>();
    public ICollection<EmailVerificationToken> EmailVerificationTokens { get; set; } = new List<EmailVerificationToken>();
    public ICollection<UserTrackOverride> Overrides { get; set; } = new List<UserTrackOverride>();
    public ICollection<Playlist> Playlists { get; set; } = new List<Playlist>();
    public ICollection<LikedTrack> LikedTracks { get; set; } = new List<LikedTrack>();
}
