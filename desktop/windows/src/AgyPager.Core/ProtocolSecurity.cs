using System.Security.Cryptography;
using System.Text;
using System.Text.Encodings.Web;
using System.Text.Json;
using System.Text.Json.Serialization;

namespace AgyPager.Core;

public enum ProtocolError
{
    InvalidVersion,
    Expired,
    Replayed,
    InvalidSignature
}

public sealed class ProtocolValidationException(ProtocolError error)
    : Exception($"Protocol validation failed: {error}")
{
    public ProtocolError Error { get; } = error;
}

public static class ControlSigner
{
    private static readonly JsonSerializerOptions CanonicalOptions = new()
    {
        Encoder = JavaScriptEncoder.UnsafeRelaxedJsonEscaping,
        DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull
    };

    public static string Sign(SignedControlEnvelope envelope, byte[] secret)
    {
        using var hmac = new HMACSHA256(secret);
        var hash = hmac.ComputeHash(SigningData(envelope));
        return Convert.ToBase64String(hash);
    }

    public static bool Verify(SignedControlEnvelope envelope, byte[] secret)
    {
        if (string.IsNullOrWhiteSpace(envelope.Signature))
        {
            return false;
        }

        byte[] signature;
        try
        {
            signature = Convert.FromBase64String(envelope.Signature);
        }
        catch (FormatException)
        {
            return false;
        }

        using var hmac = new HMACSHA256(secret);
        var expected = hmac.ComputeHash(SigningData(envelope));
        return CryptographicOperations.FixedTimeEquals(signature, expected);
    }

    public static byte[] SigningData(SignedControlEnvelope envelope)
    {
        // Sorted keys matching Swift JSONEncoder(.sortedKeys, .withoutEscapingSlashes)
        var sorted = new SortedDictionary<string, object?>(StringComparer.Ordinal)
        {
            ["action"] = JsonSerializer.SerializeToElement(envelope.Payload.Action, CanonicalOptions),
            ["taskID"] = envelope.Payload.TaskId
        };
        if (envelope.Payload.Value is not null) sorted["value"] = envelope.Payload.Value;
        if (envelope.Payload.Cwd is not null) sorted["cwd"] = envelope.Payload.Cwd;
        if (envelope.Payload.Model is not null) sorted["model"] = envelope.Payload.Model;

        var payloadText = JsonSerializer.Serialize(sorted, CanonicalOptions);

        var joined = string.Join(
            "\n",
            envelope.Version.ToString(),
            envelope.MessageId.ToString("D").ToLowerInvariant(),
            envelope.SentAt.ToString(),
            envelope.DeviceId,
            envelope.Sequence.ToString(),
            envelope.Nonce,
            envelope.Type,
            payloadText);

        return Encoding.UTF8.GetBytes(joined);
    }
}

public sealed class ReplayGuard(TimeSpan? maxClockSkew = null, TimeSpan? nonceLifetime = null)
{
    private readonly TimeSpan _maxClockSkew = maxClockSkew ?? TimeSpan.FromSeconds(90);
    private readonly TimeSpan _nonceLifetime = nonceLifetime ?? TimeSpan.FromMinutes(5);
    private readonly Dictionary<string, ulong> _highestSequence = new(StringComparer.Ordinal);
    private readonly Dictionary<string, DateTimeOffset> _nonces = new(StringComparer.Ordinal);

    public void Validate(SignedControlEnvelope envelope, byte[] secret, DateTimeOffset? now = null)
    {
        if (envelope.Version != 1)
        {
            throw new ProtocolValidationException(ProtocolError.InvalidVersion);
        }

        var current = now ?? DateTimeOffset.UtcNow;
        var sentAt = DateTimeOffset.FromUnixTimeMilliseconds(envelope.SentAt);
        if ((current - sentAt).Duration() > _maxClockSkew)
        {
            throw new ProtocolValidationException(ProtocolError.Expired);
        }

        var expiredNonces = _nonces
            .Where(kv => current - kv.Value > _nonceLifetime)
            .Select(kv => kv.Key)
            .ToList();
        foreach (var key in expiredNonces)
        {
            _nonces.Remove(key);
        }

        if (_nonces.ContainsKey(envelope.nonceOrEmpty()) ||
            (_highestSequence.TryGetValue(envelope.DeviceId, out var prevSeq) && envelope.Sequence <= prevSeq))
        {
            throw new ProtocolValidationException(ProtocolError.Replayed);
        }

        if (!ControlSigner.Verify(envelope, secret))
        {
            throw new ProtocolValidationException(ProtocolError.InvalidSignature);
        }

        _nonces[envelope.Nonce] = current;
        _highestSequence[envelope.DeviceId] = envelope.Sequence;
    }
}

file static class EnvelopeExtensions
{
    public static string nonceOrEmpty(this SignedControlEnvelope envelope) => envelope.Nonce ?? string.Empty;
}
