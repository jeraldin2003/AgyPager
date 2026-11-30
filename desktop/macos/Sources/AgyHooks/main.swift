import AgyCore
import Foundation
import Network

private final class HookClientLatch: @unchecked Sendable {
    private let lock = NSLock()
    private let semaphore = DispatchSemaphore(value: 0)
    private var done = false
    private var response = Data()

    func append(_ data: Data) {
        lock.withLock { response.append(data) }
    }

    func finish() {
        lock.withLock {
            guard !done else { return }
            done = true
            semaphore.signal()
        }
    }

    func wait(until timeout: DispatchTime) -> Data {
        _ = semaphore.wait(timeout: timeout)
        return lock.withLock { response }
    }
}

@main
struct AgyHooksCLI {
    static func main() {
        let gated = CommandLine.arguments.contains("--gate")
        let input = FileHandle.standardInput.readDataToEndOfFile()
        guard let payload = try? JSONDecoder().decode(AntigravityHookPayload.self, from: input) else {
            // Fail-open so invalid payloads never block Antigravity
            FileHandle.standardOutput.write(Data("{\"decision\":\"allow\"}\n".utf8))
            return
        }

        let envelope = HookEnvelope(gated: gated, payload: payload)
        guard let encoded = try? JSONEncoder().encode(envelope) else {
            FileHandle.standardOutput.write(Data("{\"decision\":\"allow\"}\n".utf8))
            return
        }
        let line = encoded + Data([UInt8(ascii: "\n")])

        let port = UInt16(ProcessInfo.processInfo.environment["AGYPAGER_HOOK_PORT"] ?? "") ?? 49_361
        let connection = NWConnection(
            host: "127.0.0.1",
            port: NWEndpoint.Port(rawValue: port)!,
            using: .tcp
        )
        let queue = DispatchQueue(label: "com.agypager.hook-client")
        let latch = HookClientLatch()

        connection.stateUpdateHandler = { state in
            switch state {
            case .ready:
                connection.send(content: line, completion: .contentProcessed { error in
                    if error != nil {
                        latch.finish()
                        return
                    }
                    connection.receive(minimumIncompleteLength: 1, maximumLength: 16 * 1_024) { data, _, _, _ in
                        if let data { latch.append(data) }
                        latch.finish()
                    }
                })
            case .failed, .cancelled:
                latch.finish()
            default:
                break
            }
        }
        connection.start(queue: queue)

        let isApproval = gated && payload.hookEventName == .preToolUse
        let response = latch.wait(until: .now() + (isApproval ? 3_600 : 5))
        connection.cancel()

        if response.isEmpty {
            // Fail-open on timeout (or ask locally for gated PreToolUse)
            let fallback = isApproval ? "{\"decision\":\"ask\"}\n" : "{\"decision\":\"allow\"}\n"
            FileHandle.standardOutput.write(Data(fallback.utf8))
        } else {
            FileHandle.standardOutput.write(response)
        }
    }
}
