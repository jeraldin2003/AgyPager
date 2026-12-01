import Foundation
import Network
import React

@objc(AgyMdnsLocator)
final class AgyMdnsLocator: NSObject {
    @objc
    static func requiresMainQueueSetup() -> Bool { false }

    @objc(locate:timeoutMs:resolver:rejecter:)
    func locate(
        _ serviceID: String,
        timeoutMs: NSNumber,
        resolver: @escaping RCTPromiseResolveBlock,
        rejecter: @escaping RCTPromiseRejectBlock
    ) {
        let queue = DispatchQueue(label: "com.agypager.ios.mdns")
        let browser = NWBrowser(
            for: .bonjourWithTXTRecord(type: "_agypager._tcp", domain: nil),
            using: .tcp
        )
        var finished = false
        var resolveConn: NWConnection?

        let finish: ([String: Any]?) -> Void = { result in
            guard !finished else { return }
            finished = true
            browser.cancel()
            resolveConn?.cancel()
            resolver(result)
        }

        browser.browseResultsChangedHandler = { results, _ in
            guard !finished else { return }
            for result in results {
                if case let .bonjour(record) = result.metadata,
                   record["id"] == serviceID {
                    let params = NWParameters.tcp
                    let conn = NWConnection(to: result.endpoint, using: params)
                    resolveConn = conn
                    conn.stateUpdateHandler = { state in
                        if case .ready = state,
                           case let .hostPort(host, port)? = conn.currentPath?.remoteEndpoint {
                            let hostStr = "\(host)".split(separator: "%").first.map(String.init) ?? "\(host)"
                            finish(["host": hostStr, "port": Int(port.rawValue)])
                        } else if case .failed = state {
                            finish(nil)
                        }
                    }
                    conn.start(queue: queue)
                    return
                }
            }
        }

        browser.stateUpdateHandler = { state in
            if case .failed = state { finish(nil) }
        }
        browser.start(queue: queue)

        let delay = DispatchTimeInterval.milliseconds(max(500, timeoutMs.intValue))
        queue.asyncAfter(deadline: .now() + delay) {
            finish(nil)
        }
    }
}
