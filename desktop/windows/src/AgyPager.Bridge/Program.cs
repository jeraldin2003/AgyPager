using System.Net.Sockets;
using System.Text;
using System.Text.Json;
using AgyPager.Bridge;
using AgyPager.Core;

if (args.Contains("--hook"))
{
    var gated = args.Contains("--gate");
    var stdin = await Console.In.ReadToEndAsync();
    var payload = JsonSerializer.Deserialize<AntigravityHookPayload>(stdin);
    if (payload is null)
    {
        Console.Write("{\"decision\":\"allow\"}\n");
        return 0;
    }

    var envelope = new HookEnvelope(gated, payload);
    var line = JsonSerializer.Serialize(envelope) + "\n";
    var port = int.TryParse(Environment.GetEnvironmentVariable("AGYPAGER_HOOK_PORT"), out var p) ? p : 49361;
    var timeoutMs = (gated && payload.EventName == AntigravityHookEventName.PreToolUse) ? 3_600_000 : 5_000;

    try
    {
        using var cts = new CancellationTokenSource(timeoutMs);
        using var client = new TcpClient();
        await client.ConnectAsync(System.Net.IPAddress.Loopback, port, cts.Token);
        await client.GetStream().WriteAsync(Encoding.UTF8.GetBytes(line), cts.Token);
        using var reader = new StreamReader(client.GetStream(), Encoding.UTF8);
        var response = await reader.ReadLineAsync(cts.Token);
        Console.Write((response ?? "{\"decision\":\"allow\"}") + "\n");
    }
    catch
    {
        Console.Write(gated ? "{\"decision\":\"ask\"}\n" : "{\"decision\":\"allow\"}\n");
    }
    return 0;
}

var wsPort = int.TryParse(Environment.GetEnvironmentVariable("AGYPAGER_WS_PORT"), out var wp) ? wp : 49362;
var hookPort = int.TryParse(Environment.GetEnvironmentVariable("AGYPAGER_HOOK_PORT"), out var hp) ? hp : 49361;
using var runtime = new BridgeRuntime(wsPort: wsPort, hookPort: hookPort);
runtime.Start();
Console.WriteLine($"AgyPager Windows Bridge listening (WS :{wsPort}, Hook :{hookPort})");

var quit = new ManualResetEventSlim(false);
Console.CancelKeyPress += (_, e) => { e.Cancel = true; quit.Set(); };
quit.Wait();
return 0;
