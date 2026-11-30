import Foundation

public struct HookConfigurationChange: Equatable, Sendable {
    public var changed: Bool
    public var backupURL: URL?

    public init(changed: Bool, backupURL: URL? = nil) {
        self.changed = changed
        self.backupURL = backupURL
    }
}

/// Manages Antigravity `hooks.json` (global `~/.gemini/config/hooks.json` or workspace `.agents/hooks.json`).
public struct AntigravityHookConfiguration: Sendable {
    public static let hookKey = "agypager"
    public let hooksURL: URL

    public init(hooksURL: URL? = nil) {
        self.hooksURL = hooksURL ?? FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".gemini/config/hooks.json")
    }

    public static func workspace(at root: URL) -> AntigravityHookConfiguration {
        AntigravityHookConfiguration(
            hooksURL: root.appendingPathComponent(".agents/hooks.json")
        )
    }

    public func isInstalled() -> Bool {
        guard let data = try? Data(contentsOf: hooksURL),
              let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let entry = root[Self.hookKey] as? [String: Any] else {
            return false
        }
        return (entry["enabled"] as? Bool) ?? true
    }

    public func install(
        command: String,
        gateToolApproval: Bool = true,
        now: Date = .now
    ) throws -> HookConfigurationChange {
        let existing = try? Data(contentsOf: hooksURL)
        var root: [String: Any] = [:]
        if let existing,
           let parsed = try JSONSerialization.jsonObject(with: existing) as? [String: Any] {
            root = parsed
        }

        let spec = Self.makeHookSpec(command: command, gateToolApproval: gateToolApproval)
        if let current = root[Self.hookKey],
           let currentData = try? JSONSerialization.data(withJSONObject: current, options: [.sortedKeys]),
           let nextData = try? JSONSerialization.data(withJSONObject: spec, options: [.sortedKeys]),
           currentData == nextData {
            return HookConfigurationChange(changed: false)
        }

        root[Self.hookKey] = spec
        let nextBytes = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])

        try FileManager.default.createDirectory(
            at: hooksURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let backupURL = try createBackup(existing, prefix: "hooks.json.agypager-backup", now: now)
        try nextBytes.write(to: hooksURL, options: .atomic)
        return HookConfigurationChange(changed: true, backupURL: backupURL)
    }

    public func uninstall(now: Date = .now) throws -> HookConfigurationChange {
        guard let existing = try? Data(contentsOf: hooksURL),
              var root = (try JSONSerialization.jsonObject(with: existing)) as? [String: Any],
              root.removeValue(forKey: Self.hookKey) != nil else {
            return HookConfigurationChange(changed: false)
        }

        let backupURL = try createBackup(existing, prefix: "hooks.json.agypager-backup", now: now)
        if root.isEmpty {
            try FileManager.default.removeItem(at: hooksURL)
        } else {
            let nextBytes = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
            try nextBytes.write(to: hooksURL, options: .atomic)
        }
        return HookConfigurationChange(changed: true, backupURL: backupURL)
    }

    private func createBackup(_ data: Data?, prefix: String, now: Date) throws -> URL? {
        guard let data else { return nil }
        let url = hooksURL.deletingLastPathComponent()
            .appendingPathComponent("\(prefix)-\(Int(now.timeIntervalSince1970))")
        try data.write(to: url, options: .atomic)
        return url
    }

    private static func makeHookSpec(command: String, gateToolApproval: Bool) -> [String: Any] {
        let quoted = command.contains(" ") ? "\"\(command)\"" : command
        let flatHandler: [[String: Any]] = [[
            "type": "command",
            "command": quoted,
            "timeout": 10,
        ]]
        let preToolTimeout = gateToolApproval ? 3600 : 10
        let preToolCmd = gateToolApproval ? "\(quoted) --gate" : quoted
        return [
            "enabled": true,
            "SessionStart": flatHandler,
            "PreInvocation": flatHandler,
            "PostInvocation": flatHandler,
            "Stop": flatHandler,
            "PreToolUse": [[
                "matcher": "*",
                "hooks": [[
                    "type": "command",
                    "command": preToolCmd,
                    "timeout": preToolTimeout,
                ]],
            ]],
            "PostToolUse": [[
                "matcher": "*",
                "hooks": flatHandler,
            ]],
        ]
    }
}
