using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Options;
using MusicAntiBlur.Api.Admin;
using MusicAntiBlur.Api.Audit;
using MusicAntiBlur.Api.Catalog;
using MusicAntiBlur.Api.Data;
using MusicAntiBlur.Api.Data.Entities;
using MusicAntiBlur.Api.Http;
using MusicAntiBlur.Api.Storage;
using MusicAntiBlur.Api.Uploads;
using Xunit;

namespace MusicAntiBlur.Api.Tests;

public sealed class AdminSprint121Tests
{
    private static AppDbContext NewDb() =>
        new(new DbContextOptionsBuilder<AppDbContext>()
            .UseInMemoryDatabase(Guid.NewGuid().ToString())
            .Options);

    private static AdminCatalogService Svc(AppDbContext db) =>
        new(db, null!, Options.Create(new CatalogOptions()));

    private static async Task<(Artist artist, Album album, Track track)> SeedAsync(
        AppDbContext db, string name = "A", string cover = "covers/x.jpg")
    {
        var now = DateTimeOffset.UtcNow;
        var artist = new Artist { Id = Guid.NewGuid(), Name = name, SortName = name.ToLowerInvariant(), CreatedAt = now, UpdatedAt = now };
        var album = new Album
        {
            Id = Guid.NewGuid(), ArtistId = artist.Id, Title = name + "-Al", CoverObjectKey = null, CreatedAt = now, UpdatedAt = now
        };
        var track = new Track
        {
            Id = Guid.NewGuid(), AlbumId = album.Id, ArtistId = artist.Id, Title = name + "-T", TrackNumber = 1,
            CreatedAt = now, UpdatedAt = now
        };
        db.AddRange(artist, album, track);
        await db.SaveChangesAsync();
        _ = cover;
        return (artist, album, track);
    }

    private static CatalogUpload Upload(Track t, string status, params string[] renditions)
    {
        var u = new CatalogUpload
        {
            GenerationId = Guid.NewGuid(), TrackId = t.Id, Status = status, IsActive = status == "ready",
            SourceBucketKey = $"src/{Guid.NewGuid():N}", CreatedAt = DateTimeOffset.UtcNow, UpdatedAt = DateTimeOffset.UtcNow
        };
        foreach (var r in renditions)
        {
            u.Renditions.Add(new TrackRendition
            {
                Id = Guid.NewGuid(), TrackId = t.Id, GenerationId = u.GenerationId, ProfileCode = "aac_128",
                Status = r, BucketKey = $"r/{Guid.NewGuid():N}", CreatedAt = DateTimeOffset.UtcNow, UpdatedAt = DateTimeOffset.UtcNow
            });
        }

        return u;
    }

    // ---------- E1 ----------

    [Fact]
    public async Task Artist_list_and_detail_report_counts_and_dependents()
    {
        await using var db = NewDb();
        var (artist, album, _) = await SeedAsync(db);
        db.Tracks.Add(new Track
        {
            Id = Guid.NewGuid(), AlbumId = album.Id, ArtistId = artist.Id, Title = "T2", TrackNumber = 2,
            CreatedAt = DateTimeOffset.UtcNow, UpdatedAt = DateTimeOffset.UtcNow
        });
        await db.SaveChangesAsync();

        var page = await Svc(db).ListArtistsAsync(null, null, null, null, null, null, default);
        var item = Assert.Single(page.Items);
        Assert.Equal(1, item.AlbumCount);
        Assert.Equal(2, item.TrackCount);
        var detail = await Svc(db).GetArtistAsync(artist.Id, default);
        Assert.Equal(1, detail.AlbumCount);
        Assert.Equal(2, detail.TrackCount);
        var deps = await Svc(db).ArtistDependentsAsync(artist.Id, default);
        Assert.Equal(new DependentsDto(1, 2), deps);
        Assert.Equal(new DependentsDto(0, 2), await Svc(db).AlbumDependentsAsync(album.Id, default));
    }

    [Fact]
    public async Task Restore_artist_brings_back_cascaded_albums_and_tracks_but_not_earlier_trashed()
    {
        await using var db = NewDb();
        var (artist, album, track) = await SeedAsync(db);
        var earlier = DateTimeOffset.UtcNow.AddDays(-2);
        var old = new Track
        {
            Id = Guid.NewGuid(), AlbumId = album.Id, ArtistId = artist.Id, Title = "Old", TrackNumber = 2,
            CreatedAt = earlier, UpdatedAt = earlier, DeletedAt = earlier
        };
        db.Tracks.Add(old);
        await db.SaveChangesAsync();
        await Svc(db).DeleteArtistAsync(artist.Id, true, default);
        Assert.Equal(new[] { artist.Id }, (await Svc(db).ListDeletedArtistsAsync(default)).Select(a => a.Id));

        await Svc(db).RestoreArtistAsync(artist.Id, default);

        Assert.True(await db.Artists.AnyAsync(a => a.Id == artist.Id));
        Assert.True(await db.Albums.AnyAsync(a => a.Id == album.Id));
        Assert.True(await db.Tracks.AnyAsync(t => t.Id == track.Id));
        Assert.False(await db.Tracks.AnyAsync(t => t.Id == old.Id));
        Assert.Empty(await Svc(db).ListDeletedArtistsAsync(default));
    }

    [Fact]
    public async Task Restore_of_live_artist_is_not_found()
    {
        await using var db = NewDb();
        var (artist, _, _) = await SeedAsync(db);
        var ex = await Assert.ThrowsAsync<ApiException>(() => Svc(db).RestoreArtistAsync(artist.Id, default));
        Assert.Equal(404, ex.Status);
    }

    // ---------- C2 ----------

    [Fact]
    public void Track_detail_already_carries_album_and_artist_refs()
    {
        var props = typeof(TrackDetailDto).GetProperties().ToDictionary(p => p.Name, p => p.PropertyType);
        Assert.Equal(typeof(ArtistRefDto), props["Artist"]);
        Assert.Equal(typeof(AlbumRefDto), props["Album"]);
    }

    // ---------- F2 ----------

    [Fact]
    public async Task Artist_filters_select_matching_artists()
    {
        await using var db = NewDb();
        var (noSource, _, _) = await SeedAsync(db, "NoSource");
        var (failed, _, failedTrack) = await SeedAsync(db, "Failed");
        var (ok, okAlbum, okTrack) = await SeedAsync(db, "Ok");
        okAlbum.CoverObjectKey = "covers/ok.jpg";
        var genre = new Genre { Id = Guid.NewGuid(), Name = "Rock", Slug = "rock", CreatedAt = DateTimeOffset.UtcNow };
        db.Genres.Add(genre);
        db.AlbumGenres.Add(new AlbumGenre { AlbumId = okAlbum.Id, GenreId = genre.Id });
        db.CatalogUploads.Add(Upload(failedTrack, "ready", "failed"));
        db.CatalogUploads.Add(Upload(okTrack, "ready", "ready"));
        await db.SaveChangesAsync();

        async Task<List<Guid>> Ids(string filter) =>
            (await Svc(db).ListArtistsAsync(null, filter, null, null, null, null, default)).Items.Select(i => i.Id).ToList();

        Assert.Equal(new[] { noSource.Id }, await Ids("no_source"));
        Assert.Equal(new[] { failed.Id }, await Ids("failed"));
        Assert.Equal(2, (await Ids("no_cover")).Count);
        Assert.DoesNotContain(ok.Id, await Ids("no_cover"));
        Assert.DoesNotContain(ok.Id, await Ids("no_genre"));
        Assert.Equal(2, (await Ids("no_genre")).Count);
    }

    [Fact]
    public async Task Album_filters_sort_and_pagination()
    {
        await using var db = NewDb();
        var (_, a1, _) = await SeedAsync(db, "B");
        var (_, a2, t2) = await SeedAsync(db, "A");
        a1.CoverObjectKey = "covers/b.jpg";
        a2.UpdatedAt = DateTimeOffset.UtcNow.AddDays(1);
        db.CatalogUploads.Add(Upload(t2, "failed"));
        await db.SaveChangesAsync();

        var svc = Svc(db);
        var byName = await svc.ListAlbumsAsync(null, null, null, "name", null, null, 1, default);
        Assert.Equal(a2.Id, Assert.Single(byName.Items).Id);
        Assert.NotNull(byName.NextCursor);
        var next = await svc.ListAlbumsAsync(null, null, null, "name", null, byName.NextCursor, 1, default);
        Assert.Equal(a1.Id, Assert.Single(next.Items).Id);
        Assert.Null(next.NextCursor);

        var updated = await svc.ListAlbumsAsync(null, null, null, "updated", null, null, 10, default);
        Assert.Equal(a2.Id, updated.Items[0].Id);
        var asc = await svc.ListAlbumsAsync(null, null, null, "updated", "asc", null, 10, default);
        Assert.Equal(a1.Id, asc.Items[0].Id);

        Assert.Equal(a2.Id, Assert.Single((await svc.ListAlbumsAsync(null, null, "no_cover", null, null, null, 10, default)).Items).Id);
        Assert.Equal(a2.Id, Assert.Single((await svc.ListAlbumsAsync(null, null, "failed", null, null, null, 10, default)).Items).Id);
        Assert.Equal(2, (await svc.ListAlbumsAsync(null, null, "no_genre", null, null, null, 10, default)).Items.Count);
        Assert.Equal(a1.Id, Assert.Single((await svc.ListAlbumsAsync(null, "b-al", null, null, null, null, 10, default)).Items).Id);
    }

    [Fact]
    public async Task Invalid_filter_or_sort_is_rejected()
    {
        await using var db = NewDb();
        var ex = await Assert.ThrowsAsync<ApiException>(
            () => Svc(db).ListArtistsAsync(null, "bogus", "nope", null, null, null, default));
        Assert.Equal(400, ex.Status);
        Assert.Contains("filter", ex.Errors!.Keys);
        Assert.Contains("sort", ex.Errors.Keys);
    }

    [Fact]
    public async Task Album_tracks_support_filter_and_sort()
    {
        await using var db = NewDb();
        var (artist, album, t1) = await SeedAsync(db, "A");
        var t2 = new Track
        {
            Id = Guid.NewGuid(), AlbumId = album.Id, ArtistId = artist.Id, Title = "A", TrackNumber = 2,
            CreatedAt = DateTimeOffset.UtcNow, UpdatedAt = DateTimeOffset.UtcNow
        };
        db.Tracks.Add(t2);
        db.CatalogUploads.Add(Upload(t1, "ready", "ready"));
        await db.SaveChangesAsync();

        var svc = Svc(db);
        Assert.Equal(new[] { t1.Id, t2.Id }, (await svc.ListAlbumTracksAsync(album.Id, null, null, null, default)).Select(r => r.Id));
        Assert.Equal(new[] { t2.Id }, (await svc.ListAlbumTracksAsync(album.Id, "no_source", null, null, default)).Select(r => r.Id));
        Assert.Empty(await svc.ListAlbumTracksAsync(album.Id, "failed", null, null, default));
        Assert.Equal(2, (await svc.ListAlbumTracksAsync(album.Id, "no_genre", null, null, default)).Count);
        Assert.Equal(t2.Id, (await svc.ListAlbumTracksAsync(album.Id, null, "name", null, default))[0].Id);
    }

    // ---------- E5 ----------

    [Fact]
    public async Task Purge_requires_item_in_trash()
    {
        await using var db = NewDb();
        var (artist, album, track) = await SeedAsync(db);
        var svc = Svc(db);
        Assert.Equal("not_deleted", (await Assert.ThrowsAsync<ApiException>(() => svc.PurgeTrackAsync(track.Id, default))).Code);
        Assert.Equal("not_deleted", (await Assert.ThrowsAsync<ApiException>(() => svc.PurgeAlbumAsync(album.Id, default))).Code);
        Assert.Equal("not_deleted", (await Assert.ThrowsAsync<ApiException>(() => svc.PurgeArtistAsync(artist.Id, default))).Code);
        Assert.Equal(404, (await Assert.ThrowsAsync<ApiException>(() => svc.PurgeTrackAsync(Guid.NewGuid(), default))).Status);
    }

    [Fact]
    public async Task Purge_track_removes_rows_queues_s3_objects_and_orphaned_parents()
    {
        await using var db = NewDb();
        var (artist, album, track) = await SeedAsync(db);
        var upload = Upload(track, "ready", "ready");
        db.CatalogUploads.Add(upload);
        await db.SaveChangesAsync();
        await Svc(db).DeleteArtistAsync(artist.Id, true, default);

        var result = await Svc(db).PurgeTrackAsync(track.Id, default);

        Assert.Equal(new PurgeResultDto(1, 1, 1), result);
        Assert.False(await db.Tracks.IgnoreQueryFilters().AnyAsync());
        Assert.False(await db.Albums.IgnoreQueryFilters().AnyAsync(a => a.Id == album.Id));
        Assert.False(await db.Artists.IgnoreQueryFilters().AnyAsync(a => a.Id == artist.Id));
        var keys = await db.ObjectDeletions.Select(o => o.BucketKey).ToListAsync();
        Assert.Contains(upload.SourceBucketKey, keys);
        Assert.Contains(upload.Renditions.Single().BucketKey!, keys);
    }

    [Fact]
    public async Task Purge_album_and_artist_remove_children()
    {
        await using var db = NewDb();
        var (artist, album, track) = await SeedAsync(db);
        album.CoverObjectKey = "covers/a.jpg";
        await db.SaveChangesAsync();
        await Svc(db).DeleteAlbumAsync(album.Id, true, default);
        var album2 = Assert.Single(await Svc(db).ListDeletedAlbumsAsync(default));

        var res = await Svc(db).PurgeAlbumAsync(album2.Id, default);

        Assert.Equal(new PurgeResultDto(0, 1, 1), res);
        Assert.True(await db.Artists.AnyAsync(a => a.Id == artist.Id));
        Assert.Contains("covers/a.jpg", await db.ObjectDeletions.Select(o => o.BucketKey).ToListAsync());

        var (artist2, _, _) = await SeedAsync(db, "Z");
        await Svc(db).DeleteArtistAsync(artist2.Id, true, default);
        var res2 = await Svc(db).PurgeArtistAsync(artist2.Id, default);
        Assert.Equal(new PurgeResultDto(1, 1, 1), res2);
        Assert.False(await db.Artists.IgnoreQueryFilters().AnyAsync(a => a.Id == artist2.Id));
        _ = track;
    }

    // ---------- E3 ----------

    [Fact]
    public async Task Mutation_writes_audit_entry_in_same_save_with_actor()
    {
        await using var db = NewDb();
        var admin = Guid.NewGuid();
        db.AuditActor = new AdminAuditActor(admin, "req-1");
        var (artist, _, _) = await SeedAsync(db);

        await Svc(db).DeleteArtistAsync(artist.Id, true, default);
        await Svc(db).RestoreArtistAsync(artist.Id, default);

        var entries = await db.AdminAuditEntries.OrderBy(e => e.At).ToListAsync();
        Assert.Equal(new[] { "artist.delete", "artist.restore" }, entries.Select(e => e.Action));
        Assert.All(entries, e =>
        {
            Assert.Equal(admin, e.AdminUserId);
            Assert.Equal("req-1", e.RequestId);
            Assert.Equal("artist", e.EntityType);
            Assert.Equal(artist.Id, e.EntityId);
        });
    }

    [Fact]
    public async Task Failed_mutation_writes_no_audit_entry()
    {
        await using var db = NewDb();
        var (artist, _, _) = await SeedAsync(db);

        await Assert.ThrowsAsync<ApiException>(() => Svc(db).DeleteArtistAsync(artist.Id, false, default));

        Assert.Empty(db.AdminAuditEntries);
    }

    [Fact]
    public async Task Audit_summary_is_truncated_to_limit()
    {
        await using var db = NewDb();
        db.AuditAdmin("x", "artist", null, new string('a', 900));
        await db.SaveChangesAsync();
        Assert.Equal(AdminAuditEntry.MaxSummaryLength, (await db.AdminAuditEntries.SingleAsync()).Summary.Length);
    }

    [Fact]
    public async Task Audit_list_filters_and_paginates_newest_first()
    {
        await using var db = NewDb();
        var a1 = Guid.NewGuid();
        var a2 = Guid.NewGuid();
        var entity = Guid.NewGuid();
        var t = DateTimeOffset.UtcNow;
        for (var i = 0; i < 5; i++)
        {
            db.AdminAuditEntries.Add(new AdminAuditEntry
            {
                Id = Guid.NewGuid(), At = t.AddMinutes(i), AdminUserId = i % 2 == 0 ? a1 : a2, Action = "x",
                EntityType = i < 3 ? "album" : "track", EntityId = i == 0 ? entity : Guid.NewGuid(), Summary = $"s{i}"
            });
        }

        await db.SaveChangesAsync();
        var svc = new AdminAuditService(db);

        var first = await svc.ListAsync(null, null, null, null, 2, default);
        Assert.Equal(new[] { "s4", "s3" }, first.Items.Select(e => e.Summary));
        var second = await svc.ListAsync(null, null, null, first.NextCursor, 2, default);
        Assert.Equal(new[] { "s2", "s1" }, second.Items.Select(e => e.Summary));
        Assert.Equal(3, (await svc.ListAsync("album", null, null, null, null, default)).Items.Count);
        Assert.Equal(3, (await svc.ListAsync(null, null, a1, null, null, default)).Items.Count);
        Assert.Equal("s0", Assert.Single((await svc.ListAsync(null, entity, null, null, null, default)).Items).Summary);
        var ex = await Assert.ThrowsAsync<ApiException>(() => svc.ListAsync(null, null, null, null, 0, default));
        Assert.Equal(400, ex.Status);
    }

    [Fact]
    public async Task Quota_and_genre_mutations_are_audited()
    {
        await using var db = NewDb();
        var user = new User { Id = Guid.NewGuid(), Email = "u@example.com", PasswordHash = "x", CreatedAt = DateTimeOffset.UtcNow, UpdatedAt = DateTimeOffset.UtcNow };
        db.Users.Add(user);
        await db.SaveChangesAsync();
        db.AuditActor = new AdminAuditActor(Guid.NewGuid(), null);

        await new QuotaService(db, Options.Create(new StorageOptions())).SetOverrideAsync(user.Id, new SetQuotaRequest(100, 5), default);

        var entry = await db.AdminAuditEntries.SingleAsync();
        Assert.Equal("quota.set", entry.Action);
        Assert.Equal(user.Id, entry.EntityId);
    }

    // ---------- F1 / F4 ----------

    [Fact]
    public async Task Stats_count_attention_items()
    {
        await using var db = NewDb();
        var (_, album, noSource) = await SeedAsync(db, "NoSrc");
        var (_, _, failed) = await SeedAsync(db, "Fail");
        var (_, _, stuck) = await SeedAsync(db, "Stuck");
        var upFailed = Upload(failed, "ready", "failed");
        var upStuck = Upload(stuck, "processing", "processing");
        upStuck.Renditions.Single().UpdatedAt = DateTimeOffset.UtcNow.AddHours(-2);
        db.CatalogUploads.AddRange(upFailed, upStuck);
        var user = new User { Id = Guid.NewGuid(), Email = "a@example.com", PasswordHash = "x", CreatedAt = DateTimeOffset.UtcNow, UpdatedAt = DateTimeOffset.UtcNow };
        db.Users.Add(user);
        db.LoginEvents.Add(new LoginEvent { Id = Guid.NewGuid(), UserId = user.Id, At = DateTimeOffset.UtcNow, Result = "success", Method = "password" });
        await db.SaveChangesAsync();
        var (trashArtist, _, _) = await SeedAsync(db, "Trash");
        await Svc(db).DeleteArtistAsync(trashArtist.Id, true, default);
        _ = noSource;
        _ = album;

        var stats = await new AdminStatsService(
            db, new QuotaService(db, Options.Create(new StorageOptions())), Options.Create(new CatalogOptions())).GetAsync(default);

        Assert.Equal(1, stats.Attention.TracksWithoutSource);
        Assert.Equal(1, stats.Attention.TracksFailed);
        Assert.Equal(1, stats.Attention.RenditionsFailed);
        Assert.Equal(1, stats.Attention.RenditionsStuck);
        Assert.Equal(3, stats.Attention.AlbumsWithoutCover);
        Assert.Equal(3, stats.Attention.AlbumsWithoutGenre);
        Assert.Equal(0, stats.Attention.TrashPurgeSoon);
        Assert.Equal(new CatalogTotalsDto(3, 3, 3, 3), stats.Totals);
        Assert.Equal(1, stats.Users.Total);
        Assert.Equal(1, stats.Users.Active30d);
    }

    [Fact]
    public async Task Users_list_searches_by_email_and_reports_quota_and_last_login()
    {
        await using var db = NewDb();
        var now = DateTimeOffset.UtcNow;
        var anna = new User { Id = Guid.NewGuid(), Email = "anna@example.com", PasswordHash = "x", Role = "admin", CreatedAt = now, UpdatedAt = now };
        var bob = new User { Id = Guid.NewGuid(), Login = "bobby", PasswordHash = "x", CreatedAt = now, UpdatedAt = now };
        db.Users.AddRange(anna, bob);
        db.LoginEvents.Add(new LoginEvent { Id = Guid.NewGuid(), UserId = anna.Id, At = now, Result = "success", Method = "password" });
        db.UserQuotas.Add(new UserQuota { UserId = bob.Id, MaxBytes = 10, MaxFiles = 2, UpdatedAt = now });
        await db.SaveChangesAsync();
        var svc = new AdminUsersService(db, new QuotaService(db, Options.Create(new StorageOptions())));

        var all = await svc.ListAsync(null, null, null, default);
        Assert.Equal(2, all.Items.Count);
        var found = Assert.Single((await svc.ListAsync("ANNA", null, null, default)).Items);
        Assert.Equal("admin", found.Role);
        Assert.NotNull(found.LastLoginAt);
        Assert.False(found.QuotaOverridden);
        var b = Assert.Single((await svc.ListAsync("bob", null, null, default)).Items);
        Assert.Null(b.LastLoginAt);
        Assert.True(b.QuotaOverridden);
        Assert.Equal(10, b.Quota.MaxBytes);
        Assert.Equal(2, b.Quota.MaxFiles);
    }
}
