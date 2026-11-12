using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Options;
using MusicAntiBlur.Api.Admin;
using MusicAntiBlur.Api.Auth;
using MusicAntiBlur.Api.Data;
using MusicAntiBlur.Api.Data.Entities;
using MusicAntiBlur.Api.Http;
using MusicAntiBlur.Api.Storage;
using MusicAntiBlur.Api.Uploads;
using Xunit;

namespace MusicAntiBlur.Api.Tests;

public sealed class AvatarTests
{
    private static AppDbContext NewDb() =>
        new(new DbContextOptionsBuilder<AppDbContext>()
            .UseInMemoryDatabase(Guid.NewGuid().ToString())
            .Options);

    private static double Luminance(string hex)
    {
        double Channel(int shift)
        {
            var c = ((Convert.ToInt32(hex[1..], 16) >> shift) & 0xFF) / 255.0;
            return c <= 0.03928 ? c / 12.92 : Math.Pow((c + 0.055) / 1.055, 2.4);
        }

        return 0.2126 * Channel(16) + 0.7152 * Channel(8) + 0.0722 * Channel(0);
    }

    [Fact]
    public void Palette_has_ten_unique_colors_readable_with_white_letter()
    {
        Assert.Equal(10, AvatarPalette.Colors.Count);
        Assert.Equal(10, AvatarPalette.Colors.Distinct().Count());
        foreach (var color in AvatarPalette.Colors)
        {
            Assert.Matches("^#[0-9A-F]{6}$", color);
            Assert.True(1.05 / (Luminance(color) + 0.05) >= 4.5, $"{color} contrast too low");
        }

        for (var i = 0; i < 50; i++)
        {
            Assert.Contains(AvatarPalette.Random(), AvatarPalette.Colors);
        }
    }

    [Fact]
    public void Object_key_is_per_user_and_version()
    {
        var user = Guid.NewGuid();
        var v1 = ObjectKeys.Avatar(user, Guid.NewGuid());
        Assert.StartsWith($"users/{user:D}/avatar/", v1);
        Assert.NotEqual(v1, ObjectKeys.Avatar(user, Guid.NewGuid()));
    }

    [Fact]
    public async Task Upload_rejects_missing_and_non_image_files()
    {
        await using var db = NewDb();
        var user = NewUser();
        db.Users.Add(user);
        await db.SaveChangesAsync();
        var svc = new AvatarService(db, null!, null!, null!);

        var missing = await Assert.ThrowsAsync<ApiException>(() => svc.UploadAsync(user.Id, null, default));
        Assert.Equal(400, missing.Status);
        var bad = await Assert.ThrowsAsync<ApiException>(
            () => svc.UploadAsync(user.Id, new Microsoft.AspNetCore.Http.FormFile(new MemoryStream([1, 2, 3, 4]), 0, 4, "file", "a.bin"), default));
        Assert.Contains("file", bad.Errors!.Keys);
        Assert.Null((await db.Users.FirstAsync()).AvatarObjectKey);
    }

    [Fact]
    public async Task Delete_clears_key_and_queues_object_deletion()
    {
        await using var db = NewDb();
        var user = NewUser();
        user.AvatarObjectKey = "users/x/avatar/y";
        db.Users.Add(user);
        await db.SaveChangesAsync();
        var svc = new AvatarService(db, null!, null!, null!);

        var dto = await svc.DeleteAsync(user.Id, default);

        Assert.Null(dto.AvatarUrl);
        Assert.Equal(user.AvatarColor, dto.AvatarColor);
        Assert.Null((await db.Users.FirstAsync()).AvatarObjectKey);
        var del = await db.ObjectDeletions.SingleAsync();
        Assert.Equal("users/x/avatar/y", del.BucketKey);

        await svc.DeleteAsync(user.Id, default);
        Assert.Equal(1, await db.ObjectDeletions.CountAsync());
    }

    [Fact]
    public async Task Admin_users_and_audit_expose_avatar_fields()
    {
        await using var db = NewDb();
        var admin = NewUser();
        admin.Login = "boss";
        admin.Role = "admin";
        admin.AvatarColor = "#6A1B9A";
        db.Users.Add(admin);
        db.AdminAuditEntries.Add(new AdminAuditEntry
        {
            Id = Guid.NewGuid(), At = DateTimeOffset.UtcNow, AdminUserId = admin.Id, Action = "x",
            EntityType = "album", Summary = "s"
        });
        await db.SaveChangesAsync();

        var users = new AdminUsersService(db, new QuotaService(db, Options.Create(new StorageOptions())));
        var u = Assert.Single((await users.ListAsync(null, null, null, default)).Items);
        Assert.Equal("#6A1B9A", u.AvatarColor);
        Assert.Null(u.AvatarUrl);

        var audit = await new AdminAuditService(db).ListAsync(null, null, null, null, null, default);
        var e = Assert.Single(audit.Items);
        Assert.Equal("boss", e.AdminName);
        Assert.Equal("#6A1B9A", e.AdminAvatarColor);
    }

    private static User NewUser() => new()
    {
        Id = Guid.NewGuid(), Email = "a@example.com", PasswordHash = "x", AvatarColor = AvatarPalette.Colors[0],
        CreatedAt = DateTimeOffset.UtcNow, UpdatedAt = DateTimeOffset.UtcNow
    };
}
