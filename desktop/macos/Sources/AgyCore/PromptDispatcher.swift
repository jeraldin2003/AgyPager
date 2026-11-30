import AgyShared
import Foundation

public struct PromptDispatchRequest: Sendable, Equatable {
    public var taskID: String
    public var prompt: String
    public var cwd: String?
    public var model: String?

    public init(taskID: String, prompt: String, cwd: String? = nil, model: String? = nil) {
        self.taskID = taskID
        self.prompt = prompt
        self.cwd = cwd
        self.model = model
    }
}

public struct PromptProgressEvent: Sendable, Equatable {
    public var taskID: String
    public var latestStep: String?
    public var assistantMessage: String?
    public var isFinished: Bool
    public var didFail: Bool

    public init(
        taskID: String,
        latestStep: String? = nil,
        assistantMessage: String? = nil,
        isFinished: Bool = false,
        didFail: Bool = false
    ) {
        self.taskID = taskID
        self.latestStep = latestStep
        self.assistantMessage = assistantMessage
        self.isFinished = isFinished
        self.didFail = didFail
    }
}

public protocol PromptDispatching: Sendable {
    func dispatch(_ request: PromptDispatchRequest, onProgress: @escaping @Sendable (PromptProgressEvent) -> Void) async throws -> String
}

public enum PromptDispatchError: Error, Equatable {
    case emptyPrompt
    case executableNotFound
    case ideRequestFailed(Int)
}

public final class PromptDispatcher: PromptDispatching, @unchecked Sendable {
    public let agyExecutablePath: String
    private let environment: [String: String]

    public init(
        agyExecutablePath: String? = nil,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) {
        self.environment = environment
        if let agyExecutablePath {
            self.agyExecutablePath = agyExecutablePath
        } else {
            let homeAgy = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent(".local/bin/agy").path
            self.agyExecutablePath = FileManager.default.isExecutableFile(atPath: homeAgy) ? homeAgy : "agy"
        }
    }

    public func dispatch(
        _ request: PromptDispatchRequest,
        onProgress: @escaping @Sendable (PromptProgressEvent) -> Void
    ) async throws -> String {
        let trimmed = request.prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw PromptDispatchError.emptyPrompt }

        if request.taskID == "new",
           let lsAddress = environment["ANTIGRAVITY_LS_ADDRESS"], !lsAddress.isEmpty,
           let csrfToken = environment["ANTIGRAVITY_CSRF_TOKEN"], !csrfToken.isEmpty {
            return try await dispatchToIDE(
                lsAddress: lsAddress,
                csrfToken: csrfToken,
                request: request,
                onProgress: onProgress
            )
        }

        return try await dispatchToCLI(request: request, onProgress: onProgress)
    }

    private func dispatchToIDE(
        lsAddress: String,
        csrfToken: String,
        request: PromptDispatchRequest,
        onProgress: @escaping @Sendable (PromptProgressEvent) -> Void
    ) async throws -> String {
        let url = URL(string: "http://\(lsAddress)/product.v1.ConversationService/CreateConversation")!
        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = "POST"
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.setValue("1", forHTTPHeaderField: "Connect-Protocol-Version")
        urlRequest.setValue(csrfToken, forHTTPHeaderField: "x-antigravity-csrf-token")

        var body: [String: Any] = [
            "prompt": [["text": request.prompt]],
        ]
        if let model = request.model, !model.isEmpty {
            body["model"] = model
        }
        urlRequest.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: urlRequest)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 500
        guard (200..<300).contains(status) else {
            throw PromptDispatchError.ideRequestFailed(status)
        }

        let parsed = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let conversation = parsed?["conversation"] as? [String: Any]
        let conversationId = (conversation?["id"] as? String) ?? "ide-\(UUID().uuidString.prefix(8))"

        onProgress(PromptProgressEvent(
            taskID: conversationId,
            latestStep: "Dispatched to Antigravity IDE",
            isFinished: false
        ))
        return conversationId
    }

    private func dispatchToCLI(
        request: PromptDispatchRequest,
        onProgress: @escaping @Sendable (PromptProgressEvent) -> Void
    ) async throws -> String {
        let resolvedTaskID = request.taskID == "new" ? "cli-\(UUID().uuidString.prefix(8))" : request.taskID

        var args = ["-p", request.prompt, "--output-format", "stream-json"]
        if request.taskID != "new" {
            args.append(contentsOf: ["--conversation", request.taskID])
        }
        if let model = request.model, !model.isEmpty {
            args.append(contentsOf: ["--model", model])
        }

        let process = Process()
        if agyExecutablePath.contains("/") {
            guard FileManager.default.isExecutableFile(atPath: agyExecutablePath) else {
                throw PromptDispatchError.executableNotFound
            }
            process.executableURL = URL(fileURLWithPath: agyExecutablePath)
            process.arguments = args
        } else {
            process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            process.arguments = [agyExecutablePath] + args
        }

        if let cwd = request.cwd, !cwd.isEmpty {
            process.currentDirectoryURL = URL(fileURLWithPath: cwd)
        }

        let stdoutPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = FileHandle.nullDevice

        try process.run()

        let handle = stdoutPipe.fileHandleForReading
        Task.detached {
            var buffer = Data()
            var latestText = ""
            while true {
                let chunk = handle.availableData
                if chunk.isEmpty { break }
                buffer.append(chunk)
                while let newline = buffer.firstIndex(of: UInt8(ascii: "\n")) {
                    let lineData = Data(buffer.prefix(upTo: newline))
                    buffer.removeSubrange(...newline)
                    if let parsed = Self.parseStreamJSONLine(lineData) {
                        if let text = parsed.text {
                            latestText += text
                        }
                        onProgress(PromptProgressEvent(
                            taskID: parsed.conversationId ?? resolvedTaskID,
                            latestStep: parsed.step,
                            assistantMessage: latestText.isEmpty ? nil : latestText,
                            isFinished: false
                        ))
                    }
                }
            }
            process.waitUntilExit()
            onProgress(PromptProgressEvent(
                taskID: resolvedTaskID,
                assistantMessage: latestText.isEmpty ? nil : latestText,
                isFinished: true,
                didFail: process.terminationStatus != 0
            ))
        }

        return resolvedTaskID
    }

    static func parseStreamJSONLine(_ data: Data) -> (conversationId: String?, step: String?, text: String?)? {
        guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return nil
        }
        let convID = (obj["conversationId"] as? String) ?? (obj["session_id"] as? String)
        let text = (obj["text"] as? String) ?? (obj["delta"] as? String) ?? (obj["result"] as? String)
        let step = (obj["step"] as? String) ?? (obj["type"] as? String)
        return (convID, step, text)
    }
}
