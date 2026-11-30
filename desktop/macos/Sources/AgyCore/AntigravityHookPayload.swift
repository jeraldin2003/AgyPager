import AgyShared
import Foundation

public enum AntigravityHookEventName: String, Codable, Sendable {
    case sessionStart = "SessionStart"
    case preToolUse = "PreToolUse"
    case postToolUse = "PostToolUse"
    case preInvocation = "PreInvocation"
    case postInvocation = "PostInvocation"
    case stop = "Stop"
}

public struct AntigravityToolCall: Codable, Equatable, Sendable {
    public var id: String?
    public var name: String?
    public var args: [String: String]?

    public init(id: String? = nil, name: String? = nil, args: [String: String]? = nil) {
        self.id = id
        self.name = name
        self.args = args
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(String.self, forKey: .id)
        name = try container.decodeIfPresent(String.self, forKey: .name)
        if let rawArgs = try? container.decodeIfPresent([String: AnyCodableValue].self, forKey: .args) {
            args = rawArgs.mapValues { $0.stringValue }
        } else {
            args = nil
        }
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, args
    }
}

private enum AnyCodableValue: Decodable {
    case string(String)
    case int(Int)
    case double(Double)
    case bool(Bool)
    case other

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let value = try? container.decode(String.self) { self = .string(value); return }
        if let value = try? container.decode(Int.self) { self = .int(value); return }
        if let value = try? container.decode(Double.self) { self = .double(value); return }
        if let value = try? container.decode(Bool.self) { self = .bool(value); return }
        self = .other
    }

    var stringValue: String {
        switch self {
        case let .string(v): v
        case let .int(v): String(v)
        case let .double(v): String(v)
        case let .bool(v): String(v)
        case .other: ""
        }
    }
}

public struct AntigravityHookPayload: Codable, Equatable, Sendable {
    public var conversationId: String
    public var hookEventName: AntigravityHookEventName
    public var workspacePaths: [String]?
    public var transcriptPath: String?
    public var artifactDirectoryPath: String?
    public var modelName: String?
    public var lastUserInput: String?
    public var cwd: String?
    public var stepIdx: Int?
    public var toolCall: AntigravityToolCall?

    public init(
        conversationId: String,
        hookEventName: AntigravityHookEventName,
        workspacePaths: [String]? = nil,
        transcriptPath: String? = nil,
        artifactDirectoryPath: String? = nil,
        modelName: String? = nil,
        lastUserInput: String? = nil,
        cwd: String? = nil,
        stepIdx: Int? = nil,
        toolCall: AntigravityToolCall? = nil
    ) {
        self.conversationId = conversationId
        self.hookEventName = hookEventName
        self.workspacePaths = workspacePaths
        self.transcriptPath = transcriptPath
        self.artifactDirectoryPath = artifactDirectoryPath
        self.modelName = modelName
        self.lastUserInput = lastUserInput
        self.cwd = cwd
        self.stepIdx = stepIdx
        self.toolCall = toolCall
    }

    public var inferredSource: AgentSource {
        if let transcriptPath, transcriptPath.contains("antigravity-ide") {
            return .antigravityIDE
        }
        return .antigravityCLI
    }

    public var projectName: String {
        let path = cwd ?? workspacePaths?.first ?? "Antigravity"
        let last = URL(fileURLWithPath: path).lastPathComponent
        return last.isEmpty ? "Antigravity" : last
    }

    public var activity: AgentActivity? {
        guard let name = toolCall?.name?.lowercased() else {
            return hookEventName == .preInvocation ? .thinking : nil
        }
        if name.contains("read") || name.contains("view") || name.contains("list") { return .reading }
        if name.contains("search") || name.contains("grep") || name.contains("find") { return .searching }
        if name.contains("write") || name.contains("edit") || name.contains("replace") { return .editing }
        if name.contains("command") || name.contains("run") { return .executing }
        if name.contains("browser") { return .browsing }
        if name.contains("subagent") { return .delegating }
        return .thinking
    }

    public var toolSummary: String? {
        guard let name = toolCall?.name else { return nil }
        if let cmd = toolCall?.args?["CommandLine"], !cmd.isEmpty {
            return "\(name): \(cmd)"
        }
        if let path = toolCall?.args?["Path"] ?? toolCall?.args?["TargetFile"], !path.isEmpty {
            return "\(name): \(URL(fileURLWithPath: path).lastPathComponent)"
        }
        return name
    }
}

public enum AntigravityHookDecision: String, Codable, Sendable {
    case allow
    case deny
    case ask
    case forceAsk = "force_ask"
}

public struct AntigravityHookDecisionOutput: Codable, Equatable, Sendable {
    public var decision: AntigravityHookDecision
    public var reason: String?

    public init(decision: AntigravityHookDecision, reason: String? = nil) {
        self.decision = decision
        self.reason = reason
    }

    public func encodedLine() throws -> Data {
        var data = try JSONEncoder().encode(self)
        data.append(UInt8(ascii: "\n"))
        return data
    }
}
