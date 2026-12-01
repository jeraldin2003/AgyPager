import AgyCore
import Foundation

@main
struct AgyBridgeCLI {
    static func main() throws {
        let wsPort = UInt16(ProcessInfo.processInfo.environment["AGYPAGER_WS_PORT"] ?? "") ?? 49_362
        let hookPort = UInt16(ProcessInfo.processInfo.environment["AGYPAGER_HOOK_PORT"] ?? "") ?? 49_361
        let mockAgy = ProcessInfo.processInfo.environment["AGYPAGER_AGY_PATH"]
        let dispatcher = PromptDispatcher(agyExecutablePath: mockAgy)

        let runtime = BridgeRuntime(
            wsPort: wsPort,
            hookPort: hookPort,
            promptDispatcher: dispatcher
        )
        try runtime.start()
        print("AgyPager Bridge listening (WS :\(wsPort), Hook :\(hookPort))")
        fflush(stdout)
        dispatchMain()
    }
}
