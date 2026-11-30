using System.Text.Json;
using System.Text.Json.Serialization;

namespace AgyPager.Core;

public enum AntigravityHookEventName
{
    SessionStart,
    PreToolUse,
    PostToolUse,
    PreInvocation,
    PostInvocation,
    Stop
}

public sealed class AntigravityToolCall
{
    [JsonPropertyName("id")] public string? Id { get; set; }
    [JsonPropertyName("name")] public string? Name { get; set; }
    [JsonPropertyName("args")] public Dictionary<string, JsonElement>? Args { get; set; }
}

public sealed class AntigravityHookPayload
{
    [JsonPropertyName("conversationId")] public string ConversationId { get; set; } = string.Empty;
    [JsonPropertyName("hookEventName")] public string HookEventNameRaw { get; set; } = string.Empty;
    [JsonPropertyName("workspacePaths")] public List<string>? WorkspacePaths { get; set; }
    [JsonPropertyName("transcriptPath")] public string? TranscriptPath { get; set; }
    [JsonPropertyName("artifactDirectoryPath")] public string? ArtifactDirectoryPath { get; set; }
    [JsonPropertyName("modelName")] public string? ModelName { get; set; }
    [JsonPropertyName("lastUserInput")] public string? LastUserInput { get; set; }
    [JsonPropertyName("cwd")] public string? Cwd { get; set; }
    [JsonPropertyName("stepIdx")] public int? StepIdx { get; set; }
    [JsonPropertyName("toolCall")] public AntigravityToolCall? ToolCall { get; set; }

    [JsonIgnore]
    public AntigravityHookEventName? EventName => Enum.TryParse<AntigravityHookEventName>(HookEventNameRaw, ignoreCase: false, out var parsed)
        ? parsed
        : null;

    [JsonIgnore]
    public AgentSource InferredSource => TranscriptPath?.Contains("antigravity-ide", StringComparison.OrdinalIgnoreCase) == true
        ? AgentSource.AntigravityIDE
        : AgentSource.AntigravityCLI;

    [JsonIgnore]
    public string ProjectName
    {
        get
        {
            var path = Cwd ?? WorkspacePaths?.FirstOrDefault();
            if (string.IsNullOrWhiteSpace(path)) return "Antigravity";
            var trimmed = path.TrimEnd('/', '\\');
            var name = Path.GetFileName(trimmed);
            return string.IsNullOrWhiteSpace(name) ? "Antigravity" : name;
        }
    }

    [JsonIgnore]
    public AgentActivity? Activity
    {
        get
        {
            var name = ToolCall?.Name?.ToLowerInvariant();
            if (string.IsNullOrEmpty(name))
            {
                return EventName == AntigravityHookEventName.PreInvocation ? AgentActivity.Thinking : null;
            }
            if (name.Contains("read") || name.Contains("view") || name.Contains("list")) return AgentActivity.Reading;
            if (name.Contains("search") || name.Contains("grep") || name.Contains("find")) return AgentActivity.Searching;
            if (name.Contains("write") || name.Contains("edit") || name.Contains("replace")) return AgentActivity.Editing;
            if (name.Contains("command") || name.Contains("run")) return AgentActivity.Executing;
            if (name.Contains("browser")) return AgentActivity.Browsing;
            if (name.Contains("subagent")) return AgentActivity.Delegating;
            return AgentActivity.Thinking;
        }
    }

    [JsonIgnore]
    public string? ToolSummary
    {
        get
        {
            var name = ToolCall?.Name;
            if (string.IsNullOrEmpty(name)) return null;
            if (ToolCall?.Args is not null)
            {
                if (ToolCall.Args.TryGetValue("CommandLine", out var cmd) && cmd.ValueKind == JsonValueKind.String)
                {
                    var text = cmd.GetString();
                    if (!string.IsNullOrWhiteSpace(text)) return $"{name}: {text}";
                }
                if ((ToolCall.Args.TryGetValue("Path", out var path) || ToolCall.Args.TryGetValue("TargetFile", out path))
                    && path.ValueKind == JsonValueKind.String)
                {
                    var p = path.GetString();
                    if (!string.IsNullOrWhiteSpace(p)) return $"{name}: {Path.GetFileName(p)}";
                }
            }
            return name;
        }
    }
}

public sealed record HookEnvelope(
    [property: JsonPropertyName("gated")] bool Gated,
    [property: JsonPropertyName("payload")] AntigravityHookPayload Payload);

public sealed record AntigravityHookDecisionOutput(
    [property: JsonPropertyName("decision")] string Decision,
    [property: JsonPropertyName("reason")] string? Reason = null)
{
    public string ToJsonLine() => JsonSerializer.Serialize(this) + "\n";
}
