using System.Collections.Concurrent;
using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Text.Json;

namespace AgyPager.Core;

public sealed class HookTcpServer : IPermissionResolver, IDisposable
{
    private readonly int _port;
    private readonly Func<HookEnvelope, Task> _onEvent;
    private readonly ConcurrentDictionary<string, TcpClient> _pending = new(StringComparer.Ordinal);
    private TcpListener? _listener;
    private CancellationTokenSource? _cts;

    public int Port => ((IPEndPoint?)_listener?.LocalEndpoint)?.Port ?? _port;

    public HookTcpServer(Func<HookEnvelope, Task> onEvent, int port = 49361)
    {
        _onEvent = onEvent;
        _port = port;
    }

    public void Start()
    {
        _cts = new CancellationTokenSource();
        _listener = new TcpListener(IPAddress.Loopback, _port);
        _listener.Start();
        _ = AcceptLoopAsync(_cts.Token);
    }

    public void Resolve(string sessionId, string decision)
    {
        if (!_pending.TryRemove(sessionId, out var client))
        {
            throw new PermissionExpiredException();
        }

        try
        {
            var reason = decision == "deny" ? "Denied from AgyPager mobile" : null;
            var line = new AntigravityHookDecisionOutput(decision, reason).ToJsonLine();
            var bytes = Encoding.UTF8.GetBytes(line);
            client.GetStream().Write(bytes, 0, bytes.Length);
            client.GetStream().Flush();
        }
        finally
        {
            client.Dispose();
        }
    }

    private async Task AcceptLoopAsync(CancellationToken ct)
    {
        while (!ct.IsCancellationRequested && _listener is not null)
        {
            TcpClient client;
            try
            {
                client = await _listener.AcceptTcpClientAsync(ct);
            }
            catch (OperationCanceledException)
            {
                break;
            }
            catch
            {
                continue;
            }
            _ = HandleClientAsync(client, ct);
        }
    }

    private async Task HandleClientAsync(TcpClient client, CancellationToken ct)
    {
        try
        {
            using var reader = new StreamReader(client.GetStream(), Encoding.UTF8, leaveOpen: true);
            var line = await reader.ReadLineAsync(ct);
            if (string.IsNullOrWhiteSpace(line))
            {
                client.Dispose();
                return;
            }

            var envelope = JsonSerializer.Deserialize<HookEnvelope>(line);
            if (envelope is null)
            {
                client.Dispose();
                return;
            }

            if (envelope.Gated && envelope.Payload.EventName == AntigravityHookEventName.PreToolUse)
            {
                if (_pending.TryRemove(envelope.Payload.ConversationId, out var oldClient))
                {
                    try
                    {
                        var ask = Encoding.UTF8.GetBytes(new AntigravityHookDecisionOutput("ask").ToJsonLine());
                        oldClient.GetStream().Write(ask, 0, ask.Length);
                    }
                    catch { /* ignore */ }
                    oldClient.Dispose();
                }
                _pending[envelope.Payload.ConversationId] = client;
                await _onEvent(envelope);
            }
            else
            {
                await _onEvent(envelope);
                var allow = Encoding.UTF8.GetBytes(new AntigravityHookDecisionOutput("allow").ToJsonLine());
                await client.GetStream().WriteAsync(allow, ct);
                client.Dispose();
            }
        }
        catch
        {
            client.Dispose();
        }
    }

    public void Dispose()
    {
        _cts?.Cancel();
        _listener?.Stop();
        foreach (var kv in _pending)
        {
            kv.Value.Dispose();
        }
        _pending.Clear();
    }
}
