import AgyShared
import Foundation

public protocol PermissionResolving: Sendable {
    func resolve(sessionID: String, decision: AntigravityHookDecision) throws
}

public enum PermissionResolutionError: Error, Equatable {
    case expired
}

public struct TaskCatalog: Sendable {
    private var store: TaskStore
    private var requestsByTaskID: [String: PendingRequest] = [:]
    public private(set) var revision: UInt64 = 0

    public init(restoring tasks: [TaskSnapshot] = []) {
        self.store = TaskStore(tasks: tasks)
    }

    public var tasks: [TaskSnapshot] { store.tasks }
    public var pendingRequests: [PendingRequest] { Array(requestsByTaskID.values) }

    public func snapshot(focusedTaskID: String? = nil) -> StateSnapshotPayload {
        StateSnapshotPayload(
            tasks: store.tasks,
            focusedTaskID: focusedTaskID,
            pendingRequests: pendingRequests
        )
    }

    @discardableResult
    public mutating func acceptHook(_ payload: AntigravityHookPayload, gated: Bool = false, now: Date = .now) -> Bool {
        let existing = store.tasks.first(where: { $0.id == payload.conversationId })
        let title = existing?.title ?? payload.lastUserInput ?? payload.projectName

        var task = existing ?? TaskSnapshot(
            id: payload.conversationId,
            source: payload.inferredSource,
            projectName: payload.projectName,
            title: title,
            userPrompt: payload.lastUserInput,
            lifecycle: .starting,
            startedAt: now,
            updatedAt: now,
            capabilities: [.prompt]
        )

        if let input = payload.lastUserInput, !input.isEmpty {
            task.userPrompt = input
        }
        task.updatedAt = now

        switch payload.hookEventName {
        case .sessionStart:
            task.lifecycle = .starting
            task.activity = .thinking
            task.completedAt = nil
            task.capabilities = [.prompt]
            requestsByTaskID.removeValue(forKey: task.id)

        case .preInvocation:
            task.lifecycle = .running
            task.activity = .thinking
            task.completedAt = nil
            task.capabilities = [.prompt, .interrupt]
            requestsByTaskID.removeValue(forKey: task.id)

        case .preToolUse:
            task.activity = payload.activity ?? .executing
            task.latestStep = payload.toolSummary ?? task.latestStep
            if gated {
                task.lifecycle = .waitingApproval
                task.capabilities = [.approve, .deny, .prompt]
                requestsByTaskID[task.id] = PendingRequest(
                    taskID: task.id,
                    kind: .approval,
                    summary: payload.toolSummary ?? "Approve tool call?"
                )
            } else {
                task.lifecycle = .running
                task.capabilities = [.prompt, .interrupt]
            }

        case .postToolUse, .postInvocation:
            task.lifecycle = .running
            task.activity = .thinking
            task.capabilities = [.prompt, .interrupt]
            requestsByTaskID.removeValue(forKey: task.id)

        case .stop:
            task.lifecycle = .succeeded
            task.activity = nil
            task.completedAt = now
            task.isUnread = true
            task.capabilities = [.prompt]
            requestsByTaskID.removeValue(forKey: task.id)
        }

        store.upsert(task)
        revision &+= 1
        return true
    }

    public mutating func applyControl(
        _ payload: ControlPayload,
        resolver: PermissionResolving?,
        now: Date = .now
    ) -> ControlResult {
        switch payload.action {
        case .approve, .deny:
            guard var task = store.tasks.first(where: { $0.id == payload.taskID }),
                  task.lifecycle == .waitingApproval else {
                return .rejected
            }
            let decision: AntigravityHookDecision = payload.action == .approve ? .allow : .deny
            do {
                try resolver?.resolve(sessionID: payload.taskID, decision: decision)
                task.lifecycle = .running
                task.updatedAt = now
                task.capabilities = [.prompt, .interrupt]
                requestsByTaskID.removeValue(forKey: task.id)
                store.upsert(task)
                revision &+= 1
                return .accepted
            } catch {
                task.lifecycle = .interrupted
                task.completedAt = now
                task.updatedAt = now
                task.capabilities = [.prompt]
                requestsByTaskID.removeValue(forKey: task.id)
                store.upsert(task)
                revision &+= 1
                return .expired
            }

        case .markRead:
            guard var task = store.tasks.first(where: { $0.id == payload.taskID }) else {
                return .rejected
            }
            task.isUnread = false
            store.upsert(task)
            revision &+= 1
            return .accepted

        case .prompt:
            // Handled asynchronously by PromptDispatcher; mark accepted
            return .accepted
        }
    }

    @discardableResult
    public mutating func applyPromptProgress(_ event: PromptProgressEvent, now: Date = .now) -> Bool {
        var task = store.tasks.first(where: { $0.id == event.taskID }) ?? TaskSnapshot(
            id: event.taskID,
            source: .antigravityCLI,
            projectName: "Antigravity",
            title: "Remote Prompt",
            lifecycle: .running,
            activity: .thinking,
            startedAt: now,
            updatedAt: now,
            capabilities: [.prompt]
        )
        task.updatedAt = now
        if let step = event.latestStep {
            task.latestStep = step
        }
        if let msg = event.assistantMessage {
            task.lastAssistantMessage = msg
        }
        if event.isFinished {
            task.lifecycle = event.didFail ? .interrupted : .succeeded
            task.activity = nil
            task.completedAt = now
            task.isUnread = true
            task.capabilities = [.prompt]
        } else {
            task.lifecycle = .running
            task.completedAt = nil
        }
        store.upsert(task)
        revision &+= 1
        return true
    }
}
