using System.Collections.Concurrent;
using System.Net;
using System.Net.WebSockets;
using System.Text;

namespace AgyPager.Bridge;

public sealed class LanBridgeServer : IDisposable
{
    private readonly int _port;
    private readonly Func<string> _getPairingJson;
    private readonly Action<string> _onMessage;
    private readonly Action<int> _onCountChanged;
    private readonly HttpListener _listener = new();
    private readonly ConcurrentDictionary<Guid, WebSocket> _clients = new();
    private CancellationTokenSource? _cts;

    public LanBridgeServer(
        Func<string> getPairingJson,
        Action<string> onMessage,
        Action<int> onCountChanged,
        int port = 49362)
    {
        _getPairingJson = getPairingJson;
        _onMessage = onMessage;
        _onCountChanged = onCountChanged;
        _port = port;
    }

    public void Start()
    {
        _cts = new CancellationTokenSource();
        _listener.Prefixes.Add($"http://+:{_port}/");
        _listener.Start();
        _ = AcceptLoopAsync(_cts.Token);
    }

    public void Broadcast(string text)
    {
        var bytes = Encoding.UTF8.GetBytes(text);
        foreach (var kv in _clients)
        {
            if (kv.Value.State == WebSocketState.Open)
            {
                _ = kv.Value.SendAsync(bytes, WebSocketMessageType.Text, true, CancellationToken.None);
            }
        }
    }

    private async Task AcceptLoopAsync(CancellationToken ct)
    {
        while (!ct.IsCancellationRequested && _listener.IsListening)
        {
            HttpListenerContext ctx;
            try
            {
                ctx = await _listener.GetContextAsync();
            }
            catch
            {
                break;
            }
            _ = HandleContextAsync(ctx, ct);
        }
    }

    private async Task HandleContextAsync(HttpListenerContext ctx, CancellationToken ct)
    {
        if (ctx.Request.IsWebSocketRequest)
        {
            var wsCtx = await ctx.AcceptWebSocketAsync(null);
            var id = Guid.NewGuid();
            _clients[id] = wsCtx.WebSocket;
            _onCountChanged(_clients.Count);
            await ReceiveLoopAsync(id, wsCtx.WebSocket, ct);
            return;
        }

        if (ctx.Request.Url?.AbsolutePath == "/pairing" && IPAddress.IsLoopback(ctx.Request.RemoteEndPoint.Address))
        {
            var body = Encoding.UTF8.GetBytes(_getPairingJson());
            ctx.Response.StatusCode = 200;
            ctx.Response.ContentType = "application/json; charset=utf-8";
            ctx.Response.ContentLength64 = body.Length;
            await ctx.Response.OutputStream.WriteAsync(body, ct);
            ctx.Response.Close();
            return;
        }

        ctx.Response.StatusCode = 404;
        ctx.Response.Close();
    }

    private async Task ReceiveLoopAsync(Guid id, WebSocket ws, CancellationToken ct)
    {
        var buffer = new byte[64 * 1024];
        try
        {
            while (ws.State == WebSocketState.Open && !ct.IsCancellationRequested)
            {
                var result = await ws.ReceiveAsync(buffer, ct);
                if (result.MessageType == WebSocketMessageType.Close)
                {
                    await ws.CloseAsync(WebSocketCloseStatus.NormalClosure, "", ct);
                    break;
                }
                if (result.MessageType == WebSocketMessageType.Text)
                {
                    var text = Encoding.UTF8.GetString(buffer, 0, result.Count);
                    _onMessage(text);
                }
            }
        }
        catch { /* disconnect */ }
        finally
        {
            _clients.TryRemove(id, out _);
            _onCountChanged(_clients.Count);
            ws.Dispose();
        }
    }

    public void Dispose()
    {
        _cts?.Cancel();
        _listener.Close();
        foreach (var kv in _clients) kv.Value.Dispose();
        _clients.Clear();
    }
}
