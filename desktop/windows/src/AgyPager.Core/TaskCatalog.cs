namespace AgyPager.Core;

public interface IPermissionResolver
{
    void Resolve(string sessionId, string decision);
}

public sealed class PermissionExpiredException() : Exception("Pending permission request expired.");

public sealed class TaskCatalog
{
    private readonly List<TaskSnapshot> _tasks = [];
    private readonly Dictionary<string, PendingRequest> _requestsByTaskId = new(StringComparer.Ordinal);
    private readonly TimeSpan _retention = TimeSpan.FromHours(1);
    private readonly int _capacity = 30;

    public ulong Revision { get; private set; }
    public IReadOnlyList<TaskSnapshot> Tasks => _tasks;
    public IReadOnlyList<PendingRequest> PendingRequests => _requestsByTaskId.Values.ToList();

    public StateSnapshotPayload Snapshot(string? focusedTaskId = null) =>
        new(
            _tasks.Select(t => t with { LatestStep = ToolStepSanitizer.SanitizedForTransport(t.LatestStep) }).ToList(),
            focusedTaskId,
            PendingRequests);

    public bool AcceptHook(AntigravityHookPayload payload, bool gated = false, DateTimeOffset? now = null)
    {
        if (payload.EventName is null || string.IsNullOrWhiteSpace(payload.ConversationId))
        {
            return false;
        }

        var current = now ?? DateTimeOffset.UtcNow;
        var ts = current.ToUnixTimeMilliseconds();
        var existing = _tasks.FirstOrDefault(t => t.Id == payload.ConversationId);

        var title = existing?.Title ?? payload.LastUserInput ?? payload.ProjectName;
        var userPrompt = !string.IsNullOrWhiteSpace(payload.LastUserInput) ? payload.LastUserInput : existing?.UserPrompt;

        var lifecycle = existing?.Lifecycle ?? AgentLifecycle.Starting;
        var activity = existing?.Activity;
        var latestStep = existing?.LatestStep;
        long? completedAt = existing?.CompletedAt;
        var isUnread = existing?.IsUnread ?? false;
        IReadOnlyList<TaskCapability> capabilities = existing?.Capabilities ?? [TaskCapability.Prompt];

        switch (payload.EventName.Value)
        {
            case AntigravityHookEventName.SessionStart:
                lifecycle = AgentLifecycle.Starting;
                activity = AgentActivity.Thinking;
                completedAt = null;
                capabilities = [TaskCapability.Prompt];
                _requestsByTaskId.Remove(payload.ConversationId);
                break;

            case AntigravityHookEventName.PreInvocation:
                lifecycle = AgentLifecycle.Running;
                activity = AgentActivity.Thinking;
                completedAt = null;
                capabilities = [TaskCapability.Prompt, TaskCapability.Interrupt];
                _requestsByTaskId.Remove(payload.ConversationId);
                break;

            case AntigravityHookEventName.PreToolUse:
                activity = payload.Activity ?? AgentActivity.Executing;
                latestStep = payload.ToolSummary ?? latestStep;
                if (gated)
                {
                    lifecycle = AgentLifecycle.WaitingApproval;
                    capabilities = [TaskCapability.Approve, TaskCapability.Deny, TaskCapability.Prompt];
                    _requestsByTaskId[payload.ConversationId] = new PendingRequest(
                        payload.ConversationId,
                        "approval",
                        payload.ToolSummary ?? "Approve tool call?",
                        []);
                }
                else
                {
                    lifecycle = AgentLifecycle.Running;
                    capabilities = [TaskCapability.Prompt, TaskCapability.Interrupt];
                }
                break;

            case AntigravityHookEventName.PostToolUse:
            case AntigravityHookEventName.PostInvocation:
                lifecycle = AgentLifecycle.Running;
                activity = AgentActivity.Thinking;
                capabilities = [TaskCapability.Prompt, TaskCapability.Interrupt];
                _requestsByTaskId.Remove(payload.ConversationId);
                break;

            case AntigravityHookEventName.Stop:
                lifecycle = AgentLifecycle.Succeeded;
                activity = null;
                completedAt = ts;
                isUnread = true;
                capabilities = [TaskCapability.Prompt];
                _requestsByTaskId.Remove(payload.ConversationId);
                break;
        }

        var updated = new TaskSnapshot(
            Id: payload.ConversationId,
            Source: existing?.Source ?? payload.InferredSource,
            ProjectName: existing?.ProjectName ?? payload.ProjectName,
            Title: title,
            UserPrompt: userPrompt,
            LatestStep: latestStep,
            LastAssistantMessage: existing?.LastAssistantMessage,
            Subagents: existing?.Subagents ?? [],
            Lifecycle: lifecycle,
            Activity: activity,
            StartedAt: existing?.StartedAt ?? ts,
            UpdatedAt: ts,
            CompletedAt: completedAt,
            IsUnread: isUnread,
            IsPinned: existing?.IsPinned ?? false,
            IsMuted: existing?.IsMuted ?? false,
            Capabilities: capabilities);

        Upsert(updated, current);
        Revision++;
        return true;
    }

    public ControlResult ApplyControl(ControlPayload payload, IPermissionResolver? resolver, DateTimeOffset? now = null)
    {
        var current = now ?? DateTimeOffset.UtcNow;
        var ts = current.ToUnixTimeMilliseconds();
        var existing = _tasks.FirstOrDefault(t => t.Id == payload.TaskId);

        switch (payload.Action)
        {
            case ControlAction.Approve:
            case ControlAction.Deny:
                if (existing is null || existing.Lifecycle != AgentLifecycle.WaitingApproval)
                {
                    return ControlResult.Rejected;
                }
                var decision = payload.Action == ControlAction.Approve ? "allow" : "deny";
                try
                {
                    resolver?.Resolve(payload.TaskId, decision);
                    Upsert(existing with
                    {
                        Lifecycle = AgentLifecycle.Running,
                        UpdatedAt = ts,
                        Capabilities = [TaskCapability.Prompt, TaskCapability.Interrupt]
                    }, current);
                    _requestsByTaskId.Remove(payload.TaskId);
                    Revision++;
                    return ControlResult.Accepted;
                }
                catch (PermissionExpiredException)
                {
                    Upsert(existing with
                    {
                        Lifecycle = AgentLifecycle.Interrupted,
                        CompletedAt = ts,
                        UpdatedAt = ts,
                        Capabilities = [TaskCapability.Prompt]
                    }, current);
                    _requestsByTaskId.Remove(payload.TaskId);
                    Revision++;
                    return ControlResult.Expired;
                }

            case ControlAction.MarkRead:
                if (existing is null) return ControlResult.Rejected;
                Upsert(existing with { IsUnread = false }, current);
                Revision++;
                return ControlResult.Accepted;

            case ControlAction.Prompt:
                return ControlResult.Accepted;

            default:
                return ControlResult.Rejected;
        }
    }

    public bool ApplyPromptProgress(PromptProgressEvent evt, DateTimeOffset? now = null)
    {
        var current = now ?? DateTimeOffset.UtcNow;
        var ts = current.ToUnixTimeMilliseconds();
        var existing = _tasks.FirstOrDefault(t => t.Id == evt.TaskId);

        var task = existing ?? new TaskSnapshot(
            Id: evt.TaskId,
            Source: AgentSource.AntigravityCLI,
            ProjectName: "Antigravity",
            Title: "Remote Prompt",
            UserPrompt: null,
            LatestStep: evt.LatestStep,
            LastAssistantMessage: evt.AssistantMessage,
            Subagents: [],
            Lifecycle: AgentLifecycle.Running,
            Activity: AgentActivity.Thinking,
            StartedAt: ts,
            UpdatedAt: ts,
            CompletedAt: null,
            IsUnread: false,
            IsPinned: false,
            IsMuted: false,
            Capabilities: [TaskCapability.Prompt]);

        task = task with
        {
            UpdatedAt = ts,
            LatestStep = evt.LatestStep ?? task.LatestStep,
            LastAssistantMessage = evt.AssistantMessage ?? task.LastAssistantMessage,
            Lifecycle = evt.IsFinished ? (evt.DidFail ? AgentLifecycle.Interrupted : AgentLifecycle.Succeeded) : AgentLifecycle.Running,
            Activity = evt.IsFinished ? null : AgentActivity.Thinking,
            CompletedAt = evt.IsFinished ? ts : null,
            IsUnread = evt.IsFinished || task.IsUnread
        };

        Upsert(task, current);
        Revision++;
        return true;
    }

    private void Upsert(TaskSnapshot task, DateTimeOffset now)
    {
        var idx = _tasks.FindIndex(t => t.Id == task.Id);
        if (idx >= 0) _tasks[idx] = task;
        else _tasks.Add(task);

        var cutoff = now.Subtract(_retention).ToUnixTimeMilliseconds();
        _tasks.RemoveAll(t =>
            (t.Lifecycle == AgentLifecycle.Offline && t.UpdatedAt < cutoff) ||
            ((t.Lifecycle == AgentLifecycle.Succeeded || t.Lifecycle == AgentLifecycle.Interrupted)
             && t.CompletedAt.HasValue && t.CompletedAt.Value < cutoff));

        while (_tasks.Count > _capacity)
        {
            var oldestTerminal = _tasks
                .Where(t => t.Lifecycle == AgentLifecycle.Succeeded || t.Lifecycle == AgentLifecycle.Interrupted)
                .OrderBy(t => t.UpdatedAt)
                .FirstOrDefault();
            if (oldestTerminal is null) break;
            _tasks.Remove(oldestTerminal);
        }
    }
}
