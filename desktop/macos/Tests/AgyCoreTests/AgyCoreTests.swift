import AgyShared
import Foundation
import Network
import XCTest
@testable import AgyCore

final class AgyCoreTests: XCTestCase {
    func testAntigravityHookConfigurationInstallBackupAndUninstall() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let hooksURL = dir.appendingPathComponent("hooks.json")
        try "{\"existing-hook\":{\"enabled\":true}}".data(using: .utf8)!.write(to: hooksURL)

        let config = AntigravityHookConfiguration(hooksURL: hooksURL)
        XCTAssertFalse(config.isInstalled())

        let install1 = try config.install(command: "/usr/local/bin/agypager-hooks")
        XCTAssertTrue(install1.changed)
        XCTAssertNotNil(install1.backupURL)
        XCTAssertTrue(config.isInstalled())

        let install2 = try config.install(command: "/usr/local/bin/agypager-hooks")
        XCTAssertFalse(install2.changed)

        let uninstall = try config.uninstall()
        XCTAssertTrue(uninstall.changed)
        XCTAssertFalse(config.isInstalled())

        let remaining = try JSONSerialization.jsonObject(with: Data(contentsOf: hooksURL)) as? [String: Any]
        XCTAssertNotNil(remaining?["existing-hook"])
    }

    func testTaskCatalogTransitionsAndApprovalResolution() throws {
        var catalog = TaskCatalog()
        let startPayload = AntigravityHookPayload(
            conversationId: "conv-1",
            hookEventName: .sessionStart,
            lastUserInput: "Fix build",
            cwd: "/Users/dev/AgyPager"
        )
        catalog.acceptHook(startPayload)
        XCTAssertEqual(catalog.tasks.first?.lifecycle, .starting)

        let preTool = AntigravityHookPayload(
            conversationId: "conv-1",
            hookEventName: .preToolUse,
            cwd: "/Users/dev/AgyPager",
            toolCall: AntigravityToolCall(id: "t1", name: "run_command", args: ["CommandLine": "swift test"])
        )
        catalog.acceptHook(preTool, gated: true)
        XCTAssertEqual(catalog.tasks.first?.lifecycle, .waitingApproval)
        XCTAssertEqual(catalog.pendingRequests.count, 1)

        final class MockResolver: PermissionResolving, @unchecked Sendable {
            var resolvedDecision: AntigravityHookDecision?
            func resolve(sessionID: String, decision: AntigravityHookDecision) throws {
                resolvedDecision = decision
            }
        }
        let resolver = MockResolver()
        let result = catalog.applyControl(ControlPayload(taskID: "conv-1", action: .approve), resolver: resolver)
        XCTAssertEqual(result, .accepted)
        XCTAssertEqual(resolver.resolvedDecision, .allow)
        XCTAssertEqual(catalog.tasks.first?.lifecycle, .running)
        XCTAssertTrue(catalog.pendingRequests.isEmpty)

        catalog.acceptHook(AntigravityHookPayload(conversationId: "conv-1", hookEventName: .stop))
        XCTAssertEqual(catalog.tasks.first?.lifecycle, .succeeded)
        XCTAssertEqual(catalog.tasks.first?.isUnread, true)
    }

    func testHookBridgeServerHoldsGatedPreToolUseUntilResolved() throws {
        let port: UInt16 = 49_461
        let received = expectation(description: "Hook received")
        let server = HookBridgeServer { envelope in
            if envelope.payload.hookEventName == .preToolUse {
                received.fulfill()
            }
        }
        try server.start(port: port)
        defer { server.stop() }

        let clientDone = expectation(description: "Client received decision")
        let queue = DispatchQueue(label: "test.hook.client")
        let connection = NWConnection(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!, using: .tcp)
        let envelope = HookEnvelope(
            gated: true,
            payload: AntigravityHookPayload(
                conversationId: "conv-tcp-1",
                hookEventName: .preToolUse,
                toolCall: AntigravityToolCall(name: "run_command", args: ["CommandLine": "echo hi"])
            )
        )
        let line = try JSONEncoder().encode(envelope) + Data([UInt8(ascii: "\n")])

        nonisolated(unsafe) var responseText = ""
        connection.stateUpdateHandler = { state in
            if case .ready = state {
                connection.send(content: line, completion: .contentProcessed { _ in
                    connection.receive(minimumIncompleteLength: 1, maximumLength: 4_096) { data, _, _, _ in
                        if let data {
                            responseText = String(data: data, encoding: .utf8) ?? ""
                        }
                        clientDone.fulfill()
                    }
                })
            }
        }
        connection.start(queue: queue)

        wait(for: [received], timeout: 3.0)
        try server.resolve(sessionID: "conv-tcp-1", decision: .allow)
        wait(for: [clientDone], timeout: 3.0)
        connection.cancel()

        XCTAssertTrue(responseText.contains("\"decision\":\"allow\""))
    }
}
