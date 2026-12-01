using System.Security.Cryptography;
using System.Text.Json;
using System.Text.Json.Serialization;
using AgyPager.Core;

namespace AgyPager.Bridge;

public sealed class BridgeRuntime : IDisposable
{
    private static readonly JsonSerializerOptions WireOptions = new()
    {
        DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull
    };

    private readonly object _lock = new();
    private readonly TaskCatalog _catalog = new();
    private readonly ReplayGuard _replayGuard = new();
    private readonly byte[] _secret;
    private readonly string _serviceId;
    private readonly int _wsPort;
    private readonly int _hookPort;
    private readonly string? _relayUrl;
    private readonly IPromptDispatcher _promptDispatcher;

    private HookTcpServer? _hookServer;
    private LanBridgeServer? _lanServer;
    private RelayClient? _relayClient;

    public string PairingJson { get; }

    public BridgeRuntime(
        string? serviceId = null,
        string host = "127.0.0.1",
        int wsPort = 49362,
        int hookPort = 49361,
        string? relayUrl = null,
        byte[]? secret = null,
        IPromptDispatcher? promptDispatcher = null)
    {
        _serviceId = serviceId ?? $"agypager-{Environment.MachineName}";
        _wsPort = wsPort;
        _hookPort = hookPort;
        _relayUrl = relayUrl ?? Environment.GetEnvironmentVariable("AGYPAGER_RELAY_URL");
        _secret = secret ?? RandomNumberGenerator.GetBytes(32);
        _promptDispatcher = promptDispatcher ?? new PromptDispatcher();

        var pairing = new PairingPayload(1, _serviceId, host, _wsPort, _relayUrl, Convert.ToBase64String(_secret));
        PairingJson = JsonSerializer.Serialize(pairing, WireOptions);
    }

    public void Start()
    {
        _hookServer = new HookTcpServer(envelope =>
        {
            lock (_lock)
            {
                _catalog.AcceptHook(envelope.Payload, envelope.Gated);
            }
            BroadcastSnapshot();
            return Task.CompletedTask;
        }, _hookPort);
        _hookServer.Start();

        _lanServer = new LanBridgeServer(
            () => PairingJson,
            HandleControl,
            count => { if (count > 0) BroadcastSnapshot(); },
            _wsPort);
        _lanServer.Start();

        if (!string.IsNullOrWhiteSpace(_relayUrl))
        {
            _relayClient = new RelayClient(_relayUrl!, _serviceId, HandleControl);
            _relayClient.Start();
        }
    }

    private void HandleControl(string text)
    {
        SignedControlEnvelope? envelope;
        try
        {
            envelope = JsonSerializer.Deserialize<SignedControlEnvelope>(text, WireOptions);
        }
        catch
        {
            return;
        }
        if (envelope is null) return;

        ControlResult result;
        string? reason = null;

        try
        {
            lock (_lock)
            {
                _replayGuard.Validate(envelope, _secret);
            }

            if (envelope.Payload.Action == ControlAction.Prompt)
            {
                result = ControlResult.Accepted;
                var req = new PromptDispatchRequest(
                    envelope.Payload.TaskId,
                    envelope.Payload.Value ?? "",
                    envelope.Payload.Cwd,
                    envelope.Payload.Model);
                _ = Task.Run(async () =>
                {
                    try
                    {
                        await _promptDispatcher.DispatchAsync(req, progress =>
                        {
                            lock (_lock)
                            {
                                _catalog.ApplyPromptProgress(progress);
                            }
                            BroadcastSnapshot();
                        });
                    }
                    catch { /* logged by dispatcher */ }
                });
            }
            else
            {
                lock (_lock)
                {
                    result = _catalog.ApplyControl(envelope.Payload, _hookServer);
                }
            }
        }
        catch (Exception ex)
        {
            result = ControlResult.Rejected;
            reason = ex.Message;
        }

        var ack = new MessageEnvelope<ControlAckPayload>(
            1,
            Guid.NewGuid(),
            "control.ack",
            DateTimeOffset.UtcNow.ToUnixTimeMilliseconds(),
            new ControlAckPayload(envelope.MessageId, result, reason));
        var ackText = JsonSerializer.Serialize(ack, WireOptions);
        _lanServer?.Broadcast(ackText);
        _relayClient?.Send(ackText);
        BroadcastSnapshot();
    }

    private void BroadcastSnapshot()
    {
        StateSnapshotPayload snapshot;
        lock (_lock)
        {
            snapshot = _catalog.Snapshot();
        }
        var msg = new MessageEnvelope<StateSnapshotPayload>(
            1,
            Guid.NewGuid(),
            "state.snapshot",
            DateTimeOffset.UtcNow.ToUnixTimeMilliseconds(),
            snapshot);
        var text = JsonSerializer.Serialize(msg, WireOptions);
        _lanServer?.Broadcast(text);
        _relayClient?.Send(text);
    }

    public void Dispose()
    {
        _hookServer?.Dispose();
        _lanServer?.Dispose();
        _relayClient?.Dispose();
    }
}
