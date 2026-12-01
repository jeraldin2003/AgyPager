import AgyShared
import Foundation

public final class BridgeRuntime: @unchecked Sendable {
    private let lock = NSLock()
    private var catalog = TaskCatalog()
    private var replayGuard = ReplayGuard()
    private let secret: Data
    private let serviceID: String
    private let wsPort: UInt16
    private let hookPort: UInt16
    private let relayURL: String?
    private let promptDispatcher: PromptDispatching

    private var hookServer: HookBridgeServer?
    private var webSocketServer: WebSocketServer?
    private var relayClient: RelayClient?

    public let pairingJSON: String

    public init(
        serviceID: String = "agypager-\(Host.current().localizedName ?? "mac")",
        host: String = "127.0.0.1",
        wsPort: UInt16 = 49_362,
        hookPort: UInt16 = 49_361,
        relayURL: String? = ProcessInfo.processInfo.environment["AGYPAGER_RELAY_URL"],
        secret: Data? = nil,
        promptDispatcher: PromptDispatching = PromptDispatcher()
    ) {
        self.serviceID = serviceID
        self.wsPort = wsPort
        self.hookPort = hookPort
        self.relayURL = relayURL
        self.promptDispatcher = promptDispatcher

        let resolvedSecret = secret ?? Data((0..<32).map { _ in UInt8.random(in: 0...255) })
        self.secret = resolvedSecret

        let pairing = PairingPayload(
            version: 1,
            serviceID: serviceID,
            host: host,
            port: wsPort,
            relayURL: relayURL,
            secret: resolvedSecret.base64EncodedString()
        )
        let data = (try? ProtocolCodec.encode(pairing)) ?? Data("{}".utf8)
        self.pairingJSON = String(data: data, encoding: .utf8) ?? "{}"
    }

    public func start() throws {
        let hookServer = HookBridgeServer { [weak self] envelope in
            self?.handleHook(envelope)
        }
        try hookServer.start(port: hookPort)
        self.hookServer = hookServer

        let pairing = pairingJSON
        let wsServer = WebSocketServer(
            messageHandler: { [weak self] text in
                self?.handleControl(text)
            },
            countHandler: { [weak self] count in
                if count > 0 {
                    self?.broadcastSnapshot()
                }
            },
            localHTTPHandler: { path in
                path == "/pairing" ? pairing : nil
            }
        )
        try wsServer.start(port: wsPort, serviceID: serviceID)
        self.webSocketServer = wsServer

        if let relayURL, let url = URL(string: relayURL) {
            let relay = RelayClient(relayURL: url, serviceID: serviceID) { [weak self] text in
                self?.handleControl(text)
            }
            relay.start()
            self.relayClient = relay
        }
    }

    public func stop() {
        hookServer?.stop()
        webSocketServer?.stop()
        relayClient?.stop()
    }

    private func handleHook(_ envelope: HookEnvelope) {
        lock.withLock {
            _ = catalog.acceptHook(envelope.payload, gated: envelope.gated)
        }
        broadcastSnapshot()
    }

    private func handleControl(_ text: String) {
        guard let data = text.data(using: .utf8),
              let envelope = try? ProtocolCodec.decode(SignedControlEnvelope.self, from: data) else {
            return
        }

        let result: ControlResult
        var reason: String? = nil

        do {
            try lock.withLock {
                try replayGuard.validate(envelope, secret: secret)
            }
            if envelope.payload.action == .prompt {
                result = .accepted
                let promptText = envelope.payload.value ?? ""
                let req = PromptDispatchRequest(
                    taskID: envelope.payload.taskID,
                    prompt: promptText,
                    cwd: envelope.payload.cwd,
                    model: envelope.payload.model
                )
                Task { [weak self] in
                    guard let self else { return }
                    _ = try? await self.promptDispatcher.dispatch(req) { progress in
                        self.lock.withLock {
                            _ = self.catalog.applyPromptProgress(progress)
                        }
                        self.broadcastSnapshot()
                    }
                }
            } else {
                result = lock.withLock {
                    catalog.applyControl(envelope.payload, resolver: hookServer)
                }
            }
        } catch {
            result = .rejected
            reason = "\(error)"
        }

        let ack = MessageEnvelope(
            type: "control.ack",
            payload: ControlAckPayload(requestID: envelope.messageId, result: result, reason: reason)
        )
        if let ackData = try? ProtocolCodec.encode(ack),
           let ackText = String(data: ackData, encoding: .utf8) {
            webSocketServer?.broadcast(ackText)
            relayClient?.send(ackText)
        }
        broadcastSnapshot()
    }

    private func broadcastSnapshot() {
        let snapshot = lock.withLock { catalog.snapshot() }
        let msg = MessageEnvelope(type: "state.snapshot", payload: snapshot)
        if let data = try? ProtocolCodec.encode(msg),
           let text = String(data: data, encoding: .utf8) {
            webSocketServer?.broadcast(text)
            relayClient?.send(text)
        }
    }
}
