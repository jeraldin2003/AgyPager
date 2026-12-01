using System.Net.WebSockets;
using System.Text;

namespace AgyPager.Bridge;

public sealed class RelayClient : IDisposable
{
    private readonly Uri _relayUri;
    private readonly Action<string> _onMessage;
    private readonly CancellationTokenSource _cts = new();
    private ClientWebSocket? _ws;

    public RelayClient(string relayUrl, string serviceId, Action<string> onMessage)
    {
        var sep = relayUrl.Contains('?') ? "&" : "?";
        _relayUri = new Uri($"{relayUrl}{sep}role=bridge&serviceId={Uri.EscapeDataString(serviceId)}");
        _onMessage = onMessage;
    }

    public void Start() => _ = ConnectLoopAsync(_cts.Token);

    public void Send(string text)
    {
        var ws = _ws;
        if (ws?.State == WebSocketState.Open)
        {
            _ = ws.SendAsync(Encoding.UTF8.GetBytes(text), WebSocketMessageType.Text, true, CancellationToken.None);
        }
    }

    private async Task ConnectLoopAsync(CancellationToken ct)
    {
        var buffer = new byte[64 * 1024];
        while (!ct.IsCancellationRequested)
        {
            try
            {
                using var ws = new ClientWebSocket();
                _ws = ws;
                await ws.ConnectAsync(_relayUri, ct);
                while (ws.State == WebSocketState.Open && !ct.IsCancellationRequested)
                {
                    var result = await ws.ReceiveAsync(buffer, ct);
                    if (result.MessageType == WebSocketMessageType.Close) break;
                    if (result.MessageType == WebSocketMessageType.Text)
                    {
                        _onMessage(Encoding.UTF8.GetString(buffer, 0, result.Count));
                    }
                }
            }
            catch { /* retry */ }
            _ws = null;
            try { await Task.Delay(2000, ct); } catch { break; }
        }
    }

    public void Dispose()
    {
        _cts.Cancel();
        _ws?.Dispose();
    }
}
