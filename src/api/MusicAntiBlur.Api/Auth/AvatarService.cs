using MusicAntiBlur.Api.Catalog;
using MusicAntiBlur.Api.Data;
using MusicAntiBlur.Api.Http;
using MusicAntiBlur.Api.Storage;
using MusicAntiBlur.Api.Uploads;
using Microsoft.EntityFrameworkCore;

namespace MusicAntiBlur.Api.Auth;

/// <summary>Фиксированная палитра фонов аватаров: каждый цвет даёт контраст не ниже 4.5 с белой буквой.</summary>
public static class AvatarPalette
{
    public static readonly IReadOnlyList<string> Colors =
    [
        "#C62828", "#AD1457", "#6A1B9A", "#4527A0", "#283593",
        "#1565C0", "#00695C", "#2E7D32", "#BF360C", "#455A64"
    ];

    public static string Random() => Colors[System.Security.Cryptography.RandomNumberGenerator.GetInt32(Colors.Count)];
}

/// <summary>Загрузка, удаление и подпись URL аватара пользователя (тот же S3/CDN, что у обложек).</summary>
public sealed class AvatarService(
    AppDbContext db,
    PlaybackUrlSigner signer,
    ObjectStorageClient storage,
    IHttpContextAccessor http)
{
    public string? Url(string? key)
    {
        if (string.IsNullOrWhiteSpace(key))
        {
            return null;
        }

        try
        {
            return signer.Sign(key, http.HttpContext?.Request.Host.Host, CoverImageValidation.UrlTtl).Url;
        }
        catch (ApiException)
        {
            return null;
        }
    }

    public async Task<UserDto> UploadAsync(Guid userId, IFormFile? file, CancellationToken ct)
    {
        var user = await db.Users.FirstAsync(u => u.Id == userId, ct);
        var errors = CatalogValidation.NewErrors();
        var parsed = CoverImageValidation.Read(file, errors);
        CatalogValidation.ThrowIfAny(errors);

        storage.EnsureConfigured();
        // Новый ключ на каждую загрузку: CDN и клиентский кэш не отдают старую картинку.
        var key = ObjectKeys.Avatar(userId, Guid.NewGuid());
        var ext = parsed!.ContentType == "image/png" ? ".png" : ".jpg";
        var tmp = Path.Combine(Path.GetTempPath(), $"mab-avatar-{Guid.NewGuid():N}{ext}");
        try
        {
            await File.WriteAllBytesAsync(tmp, parsed.Bytes, ct);
            await storage.PutFileAsync(key, tmp, parsed.ContentType, ct);
        }
        finally
        {
            if (File.Exists(tmp))
            {
                File.Delete(tmp);
            }
        }

        if (!string.IsNullOrWhiteSpace(user.AvatarObjectKey))
        {
            ObjectDeletionQueue.Enqueue(db, user.AvatarObjectKey, null);
        }

        user.AvatarObjectKey = key;
        user.UpdatedAt = DateTimeOffset.UtcNow;
        await db.SaveChangesAsync(ct);
        return ToDto(user);
    }

    public async Task<UserDto> DeleteAsync(Guid userId, CancellationToken ct)
    {
        var user = await db.Users.FirstAsync(u => u.Id == userId, ct);
        if (!string.IsNullOrWhiteSpace(user.AvatarObjectKey))
        {
            ObjectDeletionQueue.Enqueue(db, user.AvatarObjectKey, null);
            user.AvatarObjectKey = null;
            user.UpdatedAt = DateTimeOffset.UtcNow;
            await db.SaveChangesAsync(ct);
        }

        return ToDto(user);
    }

    public UserDto ToDto(Data.Entities.User user) =>
        new(user.Id, user.Login, user.Email, user.Role, user.EmailVerifiedAt, Url(user.AvatarObjectKey), user.AvatarColor);
}
