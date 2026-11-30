import Foundation

public enum AgentSource: String, Codable, Sendable {
    case antigravityCLI
    case antigravityIDE
}

public enum AgentLifecycle: String, Codable, CaseIterable, Sendable {
    case offline
    case idle
    case starting
    case running
    case waitingApproval
    case succeeded
    case interrupted

    public var attentionPriority: Int {
        switch self {
        case .waitingApproval: 600
        case .succeeded: 300
        case .starting, .running: 200
        case .offline, .idle, .interrupted: 100
        }
    }
}

public enum AgentActivity: String, Codable, CaseIterable, Sendable {
    case thinking
    case reading
    case searching
    case editing
    case executing
    case testing
    case browsing
    case delegating
}

public enum TaskCapability: String, Codable, CaseIterable, Sendable {
    case approve
    case deny
    case prompt
    case interrupt
}

public enum ControlAction: String, Codable, Sendable {
    case approve
    case deny
    case prompt
    case markRead
}

public enum ControlResult: String, Codable, Sendable {
    case accepted
    case rejected
    case expired
}

public struct ControlPayload: Codable, Equatable, Sendable {
    public var taskID: String
    public var action: ControlAction
    public var value: String?
    public var cwd: String?
    public var model: String?

    public init(
        taskID: String,
        action: ControlAction,
        value: String? = nil,
        cwd: String? = nil,
        model: String? = nil
    ) {
        self.taskID = taskID
        self.action = action
        self.value = value
        self.cwd = cwd
        self.model = model
    }
}

public struct SubagentSnapshot: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var displayName: String
    public var lifecycle: AgentLifecycle
    public var activity: AgentActivity?
    public var latestStep: String?
    public var startedAt: Date
    public var updatedAt: Date

    public init(
        id: String,
        displayName: String,
        lifecycle: AgentLifecycle = .running,
        activity: AgentActivity? = .thinking,
        latestStep: String? = nil,
        startedAt: Date = .now,
        updatedAt: Date = .now
    ) {
        self.id = id
        self.displayName = displayName
        self.lifecycle = lifecycle
        self.activity = activity
        self.latestStep = latestStep
        self.startedAt = startedAt
        self.updatedAt = updatedAt
    }
}

public struct TaskSnapshot: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var source: AgentSource
    public var projectName: String
    public var title: String
    public var userPrompt: String?
    public var latestStep: String?
    public var lastAssistantMessage: String?
    public var subagents: [SubagentSnapshot]
    public var lifecycle: AgentLifecycle
    public var activity: AgentActivity?
    public var startedAt: Date
    public var updatedAt: Date
    public var completedAt: Date?
    public var isUnread: Bool
    public var isPinned: Bool
    public var isMuted: Bool
    public var capabilities: Set<TaskCapability>

    public init(
        id: String,
        source: AgentSource,
        projectName: String,
        title: String? = nil,
        userPrompt: String? = nil,
        latestStep: String? = nil,
        lastAssistantMessage: String? = nil,
        subagents: [SubagentSnapshot] = [],
        lifecycle: AgentLifecycle,
        activity: AgentActivity? = nil,
        startedAt: Date = .now,
        updatedAt: Date = .now,
        completedAt: Date? = nil,
        isUnread: Bool = false,
        isPinned: Bool = false,
        isMuted: Bool = false,
        capabilities: Set<TaskCapability> = []
    ) {
        self.id = id
        self.source = source
        self.projectName = projectName
        self.title = title ?? projectName
        self.userPrompt = userPrompt
        self.latestStep = latestStep
        self.lastAssistantMessage = lastAssistantMessage
        self.subagents = subagents
        self.lifecycle = lifecycle
        self.activity = activity
        self.startedAt = startedAt
        self.updatedAt = updatedAt
        self.completedAt = completedAt
        self.isUnread = isUnread
        self.isPinned = isPinned
        self.isMuted = isMuted
        self.capabilities = capabilities
    }

    public var isTerminal: Bool {
        [.succeeded, .interrupted].contains(lifecycle)
    }
}
