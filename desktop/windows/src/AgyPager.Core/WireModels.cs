using System.Text.Json;
using System.Text.Json.Serialization;

namespace AgyPager.Core;

public sealed class CamelCaseEnumConverter<T>()
    : JsonStringEnumConverter<T>(JsonNamingPolicy.CamelCase)
    where T : struct, Enum;

[JsonConverter(typeof(CamelCaseEnumConverter<AgentSource>))]
public enum AgentSource
{
    AntigravityCLI,
    AntigravityIDE
}

[JsonConverter(typeof(CamelCaseEnumConverter<AgentLifecycle>))]
public enum AgentLifecycle
{
    Offline,
    Idle,
    Starting,
    Running,
    WaitingApproval,
    Succeeded,
    Interrupted
}

[JsonConverter(typeof(CamelCaseEnumConverter<AgentActivity>))]
public enum AgentActivity
{
    Thinking,
    Reading,
    Searching,
    Editing,
    Executing,
    Testing,
    Browsing,
    Delegating
}

[JsonConverter(typeof(CamelCaseEnumConverter<TaskCapability>))]
public enum TaskCapability
{
    Approve,
    Deny,
    Prompt,
    Interrupt
}

[JsonConverter(typeof(CamelCaseEnumConverter<ControlAction>))]
public enum ControlAction
{
    Approve,
    Deny,
    Prompt,
    MarkRead
}

[JsonConverter(typeof(CamelCaseEnumConverter<ControlResult>))]
public enum ControlResult
{
    Accepted,
    Rejected,
    Expired
}

public sealed record ControlPayload(
    [property: JsonPropertyName("taskID")] string TaskId,
    [property: JsonPropertyName("action")] ControlAction Action,
    [property: JsonPropertyName("value")] string? Value = null,
    [property: JsonPropertyName("cwd")] string? Cwd = null,
    [property: JsonPropertyName("model")] string? Model = null);

public sealed record SubagentSnapshot(
    [property: JsonPropertyName("id")] string Id,
    [property: JsonPropertyName("displayName")] string DisplayName,
    [property: JsonPropertyName("lifecycle")] AgentLifecycle Lifecycle,
    [property: JsonPropertyName("activity")] AgentActivity? Activity,
    [property: JsonPropertyName("latestStep")] string? LatestStep,
    [property: JsonPropertyName("startedAt")] long StartedAt,
    [property: JsonPropertyName("updatedAt")] long UpdatedAt);

public sealed record TaskSnapshot(
    [property: JsonPropertyName("id")] string Id,
    [property: JsonPropertyName("source")] AgentSource Source,
    [property: JsonPropertyName("projectName")] string ProjectName,
    [property: JsonPropertyName("title")] string Title,
    [property: JsonPropertyName("userPrompt")] string? UserPrompt,
    [property: JsonPropertyName("latestStep")] string? LatestStep,
    [property: JsonPropertyName("lastAssistantMessage")] string? LastAssistantMessage,
    [property: JsonPropertyName("subagents")] IReadOnlyList<SubagentSnapshot> Subagents,
    [property: JsonPropertyName("lifecycle")] AgentLifecycle Lifecycle,
    [property: JsonPropertyName("activity")] AgentActivity? Activity,
    [property: JsonPropertyName("startedAt")] long StartedAt,
    [property: JsonPropertyName("updatedAt")] long UpdatedAt,
    [property: JsonPropertyName("completedAt")] long? CompletedAt,
    [property: JsonPropertyName("isUnread")] bool IsUnread,
    [property: JsonPropertyName("isPinned")] bool IsPinned,
    [property: JsonPropertyName("isMuted")] bool IsMuted,
    [property: JsonPropertyName("capabilities")] IReadOnlyList<TaskCapability> Capabilities);

public sealed record PendingRequest(
    [property: JsonPropertyName("taskID")] string TaskId,
    [property: JsonPropertyName("kind")] string Kind,
    [property: JsonPropertyName("summary")] string? Summary,
    [property: JsonPropertyName("options")] IReadOnlyList<string> Options);

public sealed record StateSnapshotPayload(
    [property: JsonPropertyName("tasks")] IReadOnlyList<TaskSnapshot> Tasks,
    [property: JsonPropertyName("focusedTaskID")] string? FocusedTaskId = null,
    [property: JsonPropertyName("pendingRequests")] IReadOnlyList<PendingRequest>? PendingRequests = null);

public sealed record PairingPayload(
    [property: JsonPropertyName("version")] int Version,
    [property: JsonPropertyName("serviceID")] string ServiceId,
    [property: JsonPropertyName("host")] string Host,
    [property: JsonPropertyName("port")] int Port,
    [property: JsonPropertyName("relayURL")] string? RelayUrl,
    [property: JsonPropertyName("secret")] string Secret);

public sealed record MessageEnvelope<T>(
    [property: JsonPropertyName("version")] int Version,
    [property: JsonPropertyName("messageId")] Guid MessageId,
    [property: JsonPropertyName("type")] string Type,
    [property: JsonPropertyName("sentAt")] long SentAt,
    [property: JsonPropertyName("payload")] T Payload);

public sealed record SignedControlEnvelope(
    [property: JsonPropertyName("version")] int Version,
    [property: JsonPropertyName("messageId")] Guid MessageId,
    [property: JsonPropertyName("type")] string Type,
    [property: JsonPropertyName("sentAt")] long SentAt,
    [property: JsonPropertyName("deviceId")] string DeviceId,
    [property: JsonPropertyName("sequence")] ulong Sequence,
    [property: JsonPropertyName("nonce")] string Nonce,
    [property: JsonPropertyName("payload")] ControlPayload Payload,
    [property: JsonPropertyName("signature")] string Signature = "");

public sealed record ControlAckPayload(
    [property: JsonPropertyName("requestID")] Guid RequestId,
    [property: JsonPropertyName("result")] ControlResult Result,
    [property: JsonPropertyName("reason")] string? Reason = null);
