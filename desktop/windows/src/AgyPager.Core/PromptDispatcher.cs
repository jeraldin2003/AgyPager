using System.Diagnostics;
using System.Net.Http.Headers;
using System.Text;
using System.Text.Json;

namespace AgyPager.Core;

public sealed record PromptDispatchRequest(
    string TaskId,
    string Prompt,
    string? Cwd = null,
    string? Model = null);

public sealed record PromptProgressEvent(
    string TaskId,
    string? LatestStep = null,
    string? AssistantMessage = null,
    bool IsFinished = false,
    bool DidFail = false);

public interface IPromptDispatcher
{
    Task<string> DispatchAsync(
        PromptDispatchRequest request,
        Action<PromptProgressEvent> onProgress,
        CancellationToken ct = default);
}

public sealed class PromptDispatcher : IPromptDispatcher
{
    private readonly string _agyExecutable;
    private readonly IReadOnlyDictionary<string, string?> _env;
    private static readonly HttpClient SharedHttp = new();

    public PromptDispatcher(string? agyExecutable = null, IReadOnlyDictionary<string, string?>? environment = null)
    {
        _agyExecutable = string.IsNullOrWhiteSpace(agyExecutable) ? "agy" : agyExecutable;
        _env = environment ?? Environment.GetEnvironmentVariables()
            .Cast<System.Collections.DictionaryEntry>()
            .ToDictionary(e => e.Key.ToString()!, e => e.Value?.ToString(), StringComparer.OrdinalIgnoreCase);
    }

    public async Task<string> DispatchAsync(
        PromptDispatchRequest request,
        Action<PromptProgressEvent> onProgress,
        CancellationToken ct = default)
    {
        if (string.IsNullOrWhiteSpace(request.Prompt))
        {
            throw new ArgumentException("Prompt cannot be empty.", nameof(request));
        }

        if (request.TaskId == "new" &&
            _env.TryGetValue("ANTIGRAVITY_LS_ADDRESS", out var lsAddr) && !string.IsNullOrWhiteSpace(lsAddr) &&
            _env.TryGetValue("ANTIGRAVITY_CSRF_TOKEN", out var csrf) && !string.IsNullOrWhiteSpace(csrf))
        {
            return await DispatchToIdeAsync(lsAddr!, csrf!, request, onProgress, ct);
        }

        return await DispatchToCliAsync(request, onProgress, ct);
    }

    private static async Task<string> DispatchToIdeAsync(
        string lsAddress,
        string csrfToken,
        PromptDispatchRequest request,
        Action<PromptProgressEvent> onProgress,
        CancellationToken ct)
    {
        var payload = new Dictionary<string, object?>
        {
            ["prompt"] = new[] { new Dictionary<string, string> { ["text"] = request.Prompt } }
        };
        if (!string.IsNullOrWhiteSpace(request.Model))
        {
            payload["model"] = request.Model;
        }

        using var req = new HttpRequestMessage(
            HttpMethod.Post,
            $"http://{lsAddress}/product.v1.ConversationService/CreateConversation");
        req.Headers.Add("Connect-Protocol-Version", "1");
        req.Headers.Add("x-antigravity-csrf-token", csrfToken);
        req.Content = new StringContent(JsonSerializer.Serialize(payload), Encoding.UTF8, "application/json");

        using var resp = await SharedHttp.SendAsync(req, ct);
        resp.EnsureSuccessStatusCode();
        var json = await resp.Content.ReadAsStringAsync(ct);
        using var doc = JsonDocument.Parse(json);
        var convId = doc.RootElement.TryGetProperty("conversation", out var conv) &&
                     conv.TryGetProperty("id", out var idProp)
            ? idProp.GetString()
            : null;
        convId ??= $"ide-{Guid.NewGuid().ToString("N")[..8]}";

        onProgress(new PromptProgressEvent(convId, LatestStep: "Dispatched to Antigravity IDE"));
        return convId;
    }

    private Task<string> DispatchToCliAsync(
        PromptDispatchRequest request,
        Action<PromptProgressEvent> onProgress,
        CancellationToken ct)
    {
        var resolvedTaskId = request.TaskId == "new"
            ? $"cli-{Guid.NewGuid().ToString("N")[..8]}"
            : request.TaskId;

        var psi = new ProcessStartInfo
        {
            FileName = _agyExecutable,
            RedirectStandardOutput = true,
            RedirectStandardError = true,
            UseShellExecute = false,
            CreateNoWindow = true
        };
        if (!string.IsNullOrWhiteSpace(request.Cwd) && Directory.Exists(request.Cwd))
        {
            psi.WorkingDirectory = request.Cwd;
        }

        psi.ArgumentList.Add("-p");
        psi.ArgumentList.Add(request.Prompt);
        psi.ArgumentList.Add("--output-format");
        psi.ArgumentList.Add("stream-json");
        if (request.TaskId != "new")
        {
            psi.ArgumentList.Add("--conversation");
            psi.ArgumentList.Add(request.TaskId);
        }
        if (!string.IsNullOrWhiteSpace(request.Model))
        {
            psi.ArgumentList.Add("--model");
            psi.ArgumentList.Add(request.Model);
        }

        var process = Process.Start(psi) ?? throw new InvalidOperationException("Failed to start agy CLI.");
        _ = Task.Run(async () =>
        {
            var latestText = new StringBuilder();
            try
            {
                while (!process.StandardOutput.EndOfStream && !ct.IsCancellationRequested)
                {
                    var line = await process.StandardOutput.ReadLineAsync(ct);
                    if (string.IsNullOrWhiteSpace(line)) continue;
                    var parsed = ParseStreamJsonLine(line);
                    if (parsed is null) continue;
                    if (parsed.Value.Text is not null) latestText.Append(parsed.Value.Text);
                    onProgress(new PromptProgressEvent(
                        parsed.Value.ConversationId ?? resolvedTaskId,
                        LatestStep: parsed.Value.Step,
                        AssistantMessage: latestText.Length > 0 ? latestText.ToString() : null,
                        IsFinished: false));
                }
                await process.WaitForExitAsync(ct);
                onProgress(new PromptProgressEvent(
                    resolvedTaskId,
                    AssistantMessage: latestText.Length > 0 ? latestText.ToString() : null,
                    IsFinished: true,
                    DidFail: process.ExitCode != 0));
            }
            catch
            {
                onProgress(new PromptProgressEvent(resolvedTaskId, IsFinished: true, DidFail: true));
            }
            finally
            {
                process.Dispose();
            }
        }, ct);

        return Task.FromResult(resolvedTaskId);
    }

    public static (string? ConversationId, string? Step, string? Text)? ParseStreamJsonLine(string line)
    {
        try
        {
            using var doc = JsonDocument.Parse(line);
            var root = doc.RootElement;
            string? convId = root.TryGetProperty("conversationId", out var c1) ? c1.GetString()
                : root.TryGetProperty("session_id", out var c2) ? c2.GetString() : null;
            string? text = root.TryGetProperty("text", out var t1) ? t1.GetString()
                : root.TryGetProperty("delta", out var t2) ? t2.GetString()
                : root.TryGetProperty("result", out var t3) ? t3.GetString() : null;
            string? step = root.TryGetProperty("step", out var s1) ? s1.GetString()
                : root.TryGetProperty("type", out var s2) ? s2.GetString() : null;
            return (convId, step, text);
        }
        catch
        {
            return null;
        }
    }
}
