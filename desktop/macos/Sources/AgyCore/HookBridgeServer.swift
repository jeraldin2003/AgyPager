import AgyShared
import Foundation
import Network

public struct HookEnvelope: Codable, Sendable {
    public var gated: Bool
    public var payload: AntigravityHookPayload

    public init(gated: Bool, payload: AntigravityHookPayload) {
        self.gated = gated
        self.payload = payload
    }
}

public final class HookBridgeServer: PermissionResolving, @unchecked Sendable {
    public typealias EventHandler = @Sendable (HookEnvelope) -> Void

    private let queue = DispatchQueue(label: "com.agypager.hook-server")
    private let lock = NSLock()
    private var listener: NWListener?
    private var pending: [String: (id: UUID, connection: NWConnection)] = [:]
    private let eventHandler: EventHandler
    private let approvalTimeout: TimeInterval

    public init(
        approvalTimeout: TimeInterval = 60 * 60,
        eventHandler: @escaping EventHandler
    ) {
        self.approvalTimeout = approvalTimeout
        self.eventHandler = eventHandler
    }

    public func start(port: UInt16 = 49_361) throws {
        let parameters = NWParameters.tcp
        parameters.acceptLocalOnly = true
        let listener = try NWListener(using: parameters, on: NWEndpoint.Port(rawValue: port)!)
        listener.newConnectionHandler = { [weak self] connection in
            self?.accept(connection)
        }
        listener.start(queue: queue)
        self.listener = listener
    }

    public func stop() {
        listener?.cancel()
        listener = nil
        let all = lock.withLock {
            let values = Array(pending.values)
            pending.removeAll()
            return values
        }
        all.forEach { $0.connection.cancel() }
    }

    public func resolve(sessionID: String, decision: AntigravityHookDecision) throws {
        let entry = lock.withLock { pending.removeValue(forKey: sessionID) }
        guard let entry else { throw PermissionResolutionError.expired }

        let reason = decision == .deny ? "Denied from AgyPager mobile" : nil
        let output = AntigravityHookDecisionOutput(decision: decision, reason: reason)
        let data = try output.encodedLine()
        entry.connection.send(content: data, completion: .contentProcessed { _ in
            entry.connection.cancel()
        })
    }

    private func accept(_ connection: NWConnection) {
        connection.start(queue: queue)
        receive(on: connection, buffer: Data())
    }

    private func receive(on connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1_024) {
            [weak self] data, _, isComplete, error in
            guard let self else { return }
            var next = buffer
            if let data { next.append(data) }

            if let newline = next.firstIndex(of: UInt8(ascii: "\n")) {
                let line = Data(next.prefix(upTo: newline))
                self.handle(line, connection: connection)
                return
            }
            if isComplete || error != nil || next.count > 1_048_576 {
                connection.cancel()
                return
            }
            self.receive(on: connection, buffer: next)
        }
    }

    private func handle(_ data: Data, connection: NWConnection) {
        guard let envelope = try? JSONDecoder().decode(HookEnvelope.self, from: data) else {
            connection.cancel()
            return
        }

        eventHandler(envelope)

        if envelope.gated && envelope.payload.hookEventName == .preToolUse {
            let id = UUID()
            let sessionID = envelope.payload.conversationId
            let displaced = lock.withLock { () -> NWConnection? in
                let old = pending[sessionID]?.connection
                pending[sessionID] = (id: id, connection: connection)
                return old
            }
            if let displaced {
                // Fall back older request to local Antigravity prompt
                let fallback = (try? AntigravityHookDecisionOutput(decision: .ask).encodedLine()) ?? Data()
                displaced.send(content: fallback, completion: .contentProcessed { _ in displaced.cancel() })
            }
            queue.asyncAfter(deadline: .now() + approvalTimeout) { [weak self] in
                guard let self else { return }
                let expired = self.lock.withLock { () -> NWConnection? in
                    guard self.pending[sessionID]?.id == id else { return nil }
                    return self.pending.removeValue(forKey: sessionID)?.connection
                }
                expired?.cancel()
            }
        } else {
            let allow = (try? AntigravityHookDecisionOutput(decision: .allow).encodedLine()) ?? Data("{\"decision\":\"allow\"}\n".utf8)
            connection.send(content: allow, completion: .contentProcessed { _ in
                connection.cancel()
            })
        }
    }
}
