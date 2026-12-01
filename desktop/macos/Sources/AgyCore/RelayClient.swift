import Foundation

public final class RelayClient: @unchecked Sendable {
    private let lock = NSLock()
    private let relayURL: URL
    private let serviceID: String
    private let onMessage: @Sendable (String) -> Void
    private var task: URLSessionWebSocketTask?
    private var stopped = false

    public init(
        relayURL: URL,
        serviceID: String,
        onMessage: @escaping @Sendable (String) -> Void
    ) {
        self.relayURL = relayURL
        self.serviceID = serviceID
        self.onMessage = onMessage
    }

    public func start() {
        lock.withLock { stopped = false }
        connect()
    }

    public func stop() {
        let current = lock.withLock { () -> URLSessionWebSocketTask? in
            stopped = true
            let t = task
            task = nil
            return t
        }
        current?.cancel(with: .normalClosure, reason: nil)
    }

    public func send(_ text: String) {
        let current = lock.withLock { task }
        current?.send(.string(text)) { _ in }
    }

    private func connect() {
        let isStopped = lock.withLock { stopped }
        guard !isStopped else { return }

        var components = URLComponents(url: relayURL, resolvingAgainstBaseURL: false)
        var items = components?.queryItems ?? []
        items.append(URLQueryItem(name: "role", value: "bridge"))
        items.append(URLQueryItem(name: "serviceId", value: serviceID))
        components?.queryItems = items

        guard let wsURL = components?.url else { return }
        let wsTask = URLSession.shared.webSocketTask(with: wsURL)
        lock.withLock { task = wsTask }
        wsTask.resume()
        receiveLoop(wsTask)
    }

    private func receiveLoop(_ wsTask: URLSessionWebSocketTask) {
        wsTask.receive { [weak self] result in
            guard let self else { return }
            switch result {
            case let .success(.string(text)):
                self.onMessage(text)
                self.receiveLoop(wsTask)
            case .success:
                self.receiveLoop(wsTask)
            case .failure:
                let isStopped = self.lock.withLock { self.stopped }
                guard !isStopped else { return }
                DispatchQueue.global().asyncAfter(deadline: .now() + 2) {
                    self.connect()
                }
            }
        }
    }
}
