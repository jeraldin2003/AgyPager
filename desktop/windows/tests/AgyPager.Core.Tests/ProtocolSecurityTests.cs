using System.Text;
using AgyPager.Core;
using Xunit;

namespace AgyPager.Core.Tests;

public sealed class ProtocolSecurityTests
{
    private static readonly byte[] TestSecret = Encoding.UTF8.GetBytes("agypager-phase1-shared-secret-key");

    [Fact]
    public void SignAndVerify_ValidPromptEnvelope_Succeeds()
    {
        var now = DateTimeOffset.FromUnixTimeSeconds(1_785_067_200);
        var envelope = new SignedControlEnvelope(
            Version: 1,
            MessageId: Guid.Parse("11111111-2222-3333-4444-555555555555"),
            Type: "control.request",
            SentAt: now.ToUnixTimeMilliseconds(),
            DeviceId: "phone-fixture-01",
            Sequence: 1,
            Nonce: "nonce-fixture-001",
            Payload: new ControlPayload(
                TaskId: "new",
                Action: ControlAction.Prompt,
                Value: "Run tests",
                Cwd: "/Users/dev/Projects/AgyPager",
                Model: "flash"));

        var signed = envelope with { Signature = ControlSigner.Sign(envelope, TestSecret) };

        Assert.True(ControlSigner.Verify(signed, TestSecret));

        var guard = new ReplayGuard();
        guard.Validate(signed, TestSecret, now);
    }

    [Fact]
    public void CrossPlatformCanonicalSigningVector_MatchesSwiftAndTypeScript()
    {
        var envelope = new SignedControlEnvelope(
            Version: 1,
            MessageId: Guid.Parse("11111111-2222-3333-4444-555555555555"),
            Type: "control.request",
            SentAt: 1_785_067_200_000,
            DeviceId: "phone-fixture-01",
            Sequence: 1,
            Nonce: "nonce-fixture-001",
            Payload: new ControlPayload(
                TaskId: "new",
                Action: ControlAction.Prompt,
                Value: "Run tests",
                Cwd: "/Users/dev/Projects/AgyPager",
                Model: "flash"));

        var signingString = Encoding.UTF8.GetString(ControlSigner.SigningData(envelope));
        Assert.Equal(
            "1\n11111111-2222-3333-4444-555555555555\n1785067200000\nphone-fixture-01\n1\nnonce-fixture-001\ncontrol.request\n{\"action\":\"prompt\",\"cwd\":\"/Users/dev/Projects/AgyPager\",\"model\":\"flash\",\"taskID\":\"new\",\"value\":\"Run tests\"}",
            signingString);
    }

    [Fact]
    public void ReplayGuard_RejectsReplayedExpiredAndInvalidSignature()
    {
        var now = DateTimeOffset.FromUnixTimeSeconds(1_785_067_200);
        var envelope = new SignedControlEnvelope(
            Version: 1,
            MessageId: Guid.NewGuid(),
            Type: "control.request",
            SentAt: now.ToUnixTimeMilliseconds(),
            DeviceId: "phone-1",
            Sequence: 1,
            Nonce: "nonce-1",
            Payload: new ControlPayload("conv-1", ControlAction.Approve));
        var signed = envelope with { Signature = ControlSigner.Sign(envelope, TestSecret) };

        var guard = new ReplayGuard();
        guard.Validate(signed, TestSecret, now);

        var replayEx = Assert.Throws<ProtocolValidationException>(() => guard.Validate(signed, TestSecret, now));
        Assert.Equal(ProtocolError.Replayed, replayEx.Error);

        var expired = envelope with { SentAt = now.AddSeconds(-120).ToUnixTimeMilliseconds(), Nonce = "nonce-2", Sequence = 2 };
        expired = expired with { Signature = ControlSigner.Sign(expired, TestSecret) };
        var expiredEx = Assert.Throws<ProtocolValidationException>(() => guard.Validate(expired, TestSecret, now));
        Assert.Equal(ProtocolError.Expired, expiredEx.Error);

        var tampered = envelope with { Nonce = "nonce-3", Sequence = 3, Signature = "bad-sig" };
        var sigEx = Assert.Throws<ProtocolValidationException>(() => guard.Validate(tampered, TestSecret, now));
        Assert.Equal(ProtocolError.InvalidSignature, sigEx.Error);
    }

    [Fact]
    public void ToolStepSanitizer_NormalizesWhitespaceAndTruncates()
    {
        Assert.Equal("line1 line2", ToolStepSanitizer.SanitizedForTransport("  line1\r\nline2  "));
        Assert.Null(ToolStepSanitizer.SanitizedForTransport("   \n  "));
        var longText = new string('a', 150);
        var sanitized = ToolStepSanitizer.SanitizedForTransport(longText);
        Assert.NotNull(sanitized);
        Assert.Equal(120, sanitized!.Length);
        Assert.EndsWith("…", sanitized);
    }
}
