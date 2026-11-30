using System.Net.Sockets;
using System.Text;
using System.Text.Json;
using AgyPager.Core;
using Xunit;

namespace AgyPager.Core.Tests;

public sealed class AntigravityCoreTests
{
    [Fact]
    public void HookConfiguration_InstallBackupAndUninstall_PreservesExistingHooks()
    {
        var dir = Path.Combine(Path.GetTempPath(), "agypager-test-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(dir);
        try
        {
            var hooksPath = Path.Combine(dir, "hooks.json");
            File.WriteAllText(hooksPath, "{\"existing-hook\":{\"enabled\":true}}");

            var config = new AntigravityHookConfiguration(hooksPath);
            Assert.False(config.IsInstalled());

            var install1 = config.Install(@"C:\Tools\AgyPager.Bridge.exe");
            Assert.True(install1.Changed);
            Assert.NotNull(install1.BackupPath);
            Assert.True(config.IsInstalled());

            var install2 = config.Install(@"C:\Tools\AgyPager.Bridge.exe");
            Assert.False(install2.Changed);

            var uninstall = config.Uninstall();
            Assert.True(uninstall.Changed);
            Assert.False(config.IsInstalled());
            Assert.Contains("existing-hook", File.ReadAllText(hooksPath));
        }
        finally
        {
            Directory.Delete(dir, recursive: true);
        }
    }

    [Fact]
    public void TaskCatalog_TransitionsAndApprovalFlow()
    {
        var catalog = new TaskCatalog();
        catalog.AcceptHook(new AntigravityHookPayload
        {
            ConversationId = "conv-win-1",
            HookEventNameRaw = "SessionStart",
            LastUserInput = "Fix Windows build",
            Cwd = @"C:\Projects\AgyPager"
        });
        Assert.Equal(AgentLifecycle.Starting, catalog.Tasks[0].Lifecycle);

        catalog.AcceptHook(new AntigravityHookPayload
        {
            ConversationId = "conv-win-1",
            HookEventNameRaw = "PreToolUse",
            ToolCall = new AntigravityToolCall
            {
                Name = "run_command",
                Args = new Dictionary<string, JsonElement>
                {
                    ["CommandLine"] = JsonDocument.Parse("\"dotnet test\"").RootElement
                }
            }
        }, gated: true);
        Assert.Equal(AgentLifecycle.WaitingApproval, catalog.Tasks[0].Lifecycle);
        Assert.Single(catalog.PendingRequests);

        var resolver = new StubResolver();
        var result = catalog.ApplyControl(new ControlPayload("conv-win-1", ControlAction.Approve), resolver);
        Assert.Equal(ControlResult.Accepted, result);
        Assert.Equal("allow", resolver.LastDecision);
        Assert.Equal(AgentLifecycle.Running, catalog.Tasks[0].Lifecycle);

        catalog.AcceptHook(new AntigravityHookPayload
        {
            ConversationId = "conv-win-1",
            HookEventNameRaw = "Stop"
        });
        Assert.Equal(AgentLifecycle.Succeeded, catalog.Tasks[0].Lifecycle);
        Assert.True(catalog.Tasks[0].IsUnread);
    }

    [Fact]
    public async Task HookTcpServer_HoldsGatedPreToolUseUntilResolved()
    {
        var tcs = new TaskCompletionSource<HookEnvelope>();
        using var server = new HookTcpServer(env =>
        {
            tcs.TrySetResult(env);
            return Task.CompletedTask;
        }, port: 0);
        server.Start();

        using var client = new TcpClient();
        await client.ConnectAsync(System.Net.IPAddress.Loopback, server.Port);
        var envelope = new HookEnvelope(
            Gated: true,
            Payload: new AntigravityHookPayload
            {
                ConversationId = "conv-tcp-win",
                HookEventNameRaw = "PreToolUse",
                ToolCall = new AntigravityToolCall { Name = "run_command" }
            });
        var jsonLine = JsonSerializer.Serialize(envelope) + "\n";
        await client.GetStream().WriteAsync(Encoding.UTF8.GetBytes(jsonLine));

        var received = await tcs.Task.WaitAsync(TimeSpan.FromSeconds(3));
        Assert.Equal("conv-tcp-win", received.Payload.ConversationId);

        server.Resolve("conv-tcp-win", "deny");

        using var reader = new StreamReader(client.GetStream(), Encoding.UTF8);
        var response = await reader.ReadLineAsync().WaitAsync(TimeSpan.FromSeconds(3));
        Assert.NotNull(response);
        Assert.Contains("\"decision\":\"deny\"", response);
    }

    private sealed class StubResolver : IPermissionResolver
    {
        public string? LastDecision { get; private set; }
        public void Resolve(string sessionId, string decision) => LastDecision = decision;
    }
}
