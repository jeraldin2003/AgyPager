import AgyShared
import Foundation
import XCTest
@testable import AgyCore

final class PromptDispatcherTests: XCTestCase {
    func testDispatchToMockAgyCLISteamsNDJSONAndUpdatesCatalog() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let mockAgy = dir.appendingPathComponent("mock-agy.sh")
        let script = """
        #!/bin/sh
        echo '{"type":"thinking","step":"Analyzing repo"}'
        echo '{"delta":"Hello "}'
        echo '{"delta":"from mock agy"}'
        """
        try script.write(to: mockAgy, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: mockAgy.path)

        let dispatcher = PromptDispatcher(agyExecutablePath: mockAgy.path, environment: [:])
        let finished = expectation(description: "CLI stream finished")
        nonisolated(unsafe) var events: [PromptProgressEvent] = []

        let taskID = try await dispatcher.dispatch(
            PromptDispatchRequest(taskID: "new", prompt: "Say hello", cwd: dir.path, model: "flash")
        ) { event in
            events.append(event)
            if event.isFinished {
                finished.fulfill()
            }
        }

        await fulfillment(of: [finished], timeout: 5.0)
        XCTAssertTrue(taskID.hasPrefix("cli-"))
        XCTAssertEqual(events.last?.didFail, false)
        XCTAssertEqual(events.last?.assistantMessage, "Hello from mock agy")

        var catalog = TaskCatalog()
        for evt in events {
            catalog.applyPromptProgress(evt)
        }
        XCTAssertEqual(catalog.tasks.first?.lifecycle, .succeeded)
        XCTAssertEqual(catalog.tasks.first?.lastAssistantMessage, "Hello from mock agy")
    }

    func testEmptyPromptThrows() async {
        let dispatcher = PromptDispatcher(agyExecutablePath: "/bin/echo")
        do {
            _ = try await dispatcher.dispatch(PromptDispatchRequest(taskID: "new", prompt: "   ")) { _ in }
            XCTFail("Expected emptyPrompt error")
        } catch let error as PromptDispatchError {
            XCTAssertEqual(error, .emptyPrompt)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }
}
