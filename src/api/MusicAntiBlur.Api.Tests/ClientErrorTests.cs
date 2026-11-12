using MusicAntiBlur.Api.Observability;
using Xunit;

namespace MusicAntiBlur.Api.Tests;

public sealed class ClientErrorTests
{
    private static ClientErrorReport Report(string? message = "boom", string? app = "app", string? source = "flutter", string? stack = null) =>
        new(app, source, message, stack, "android", "/home", "rid-1");

    [Theory]
    [InlineData(null)]
    [InlineData("")]
    [InlineData("   ")]
    public void Report_without_message_is_rejected(string? message) =>
        Assert.Null(ClientErrorEndpoints.Normalize(Report(message)));

    [Fact]
    public void Unknown_app_and_source_are_replaced()
    {
        var e = ClientErrorEndpoints.Normalize(Report(app: "evil", source: "x"))!;
        Assert.Equal("unknown", e.App);
        Assert.Equal("unknown", e.Source);
    }

    [Fact]
    public void Known_values_are_kept_case_insensitive()
    {
        var e = ClientErrorEndpoints.Normalize(Report(app: "ADMIN", source: "Zone"))!;
        Assert.Equal("admin", e.App);
        Assert.Equal("zone", e.Source);
    }

    [Fact]
    public void Long_fields_are_truncated()
    {
        var e = ClientErrorEndpoints.Normalize(Report(new string('a', 5000), stack: new string('s', 20000)))!;
        Assert.Equal(ClientErrorEndpoints.MaxMessage + 1, e.Message.Length);
        Assert.Equal(ClientErrorEndpoints.MaxStack + 1, e.Stack.Length);
    }

    [Fact]
    public void Secrets_are_redacted_and_control_chars_removed()
    {
        var e = ClientErrorEndpoints.Normalize(Report(
            "GET /hubs?access_token=eyJsecret failed\r\nAuthorization: Bearer abc.def",
            stack: "#0 main\n#1 x?token=zzz"))!;
        Assert.DoesNotContain("eyJsecret", e.Message);
        Assert.DoesNotContain("abc.def", e.Message);
        Assert.DoesNotContain("\n", e.Message);
        Assert.DoesNotContain("zzz", e.Stack);
        Assert.Contains("\n", e.Stack);
    }
}
