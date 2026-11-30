# AgyPager Implementation Plan

> **Scope**: Antigravity CLI (`agy`) and Antigravity IDE on **macOS**, paired with **React Native (native iOS & Android)** only.
> **Core Features**:
> 1. **Chat / Prompt from anywhere**: Start new Antigravity conversations or continue existing ones from your phone (LAN or WAN Relay).
> 2. **Notifications & Approvals**: Real-time task lifecycle updates, `PreToolUse` Approve/Deny from phone, 8-bit chiptune sound cues, haptics/vibration, and mobile notifications.
>
> **Rule for Executing Agents**: Complete one phase at a time. Run every test in that phase's **Verification Gate** and confirm 100% pass before committing to `master` and pushing to GitHub. Do not invent APIs or fields not documented here or verified in the codebase.

---

## 1. System Architecture

```text
┌─────────────────────────────┐   hooks.json (stdin/stdout)   ┌──────────────────────────┐
│ Antigravity CLI / IDE       │ ────────────────────────────► │ agypager-hooks (Swift)   │
│                             │ ◄──────────────────────────── │ <5ms startup, 127.0.0.1  │
│  • hooks.json lifecycle     │   {"decision":"allow|deny"}   │ :49361 TCP               │
│  • agy -p / --resume        │                               └────────────┬─────────────┘
│  • ConversationService HTTP │                                            │
└──────────────▲──────────────┘                                            ▼
               │                                              ┌──────────────────────────┐
               │ prompt dispatch                              │ agypager-bridge (Swift)  │
               └──────────────────────────────────────────────┤  • HookBridgeServer      │
                                                              │  • TaskCatalog + Store   │
                                                              │  • PromptDispatcher      │
                                                              │  • WebSocketServer:49362 │
                                                              │  • RelayClient (WSS)     │
                                                              └────────────┬─────────────┘
                                                                           │
                       ┌─────────────────── LAN (ws:// + mDNS) ────────────┤
                       │                                                   │
                       │                   WAN (wss:// Relay)              │
                       ▼                                                   ▼
┌────────────────────────────────────────────────────────────────────────────────────────┐
│ AgyPager Mobile (React Native — iOS & Android)                                         │
│  • PhoneSession (LAN mDNS auto-discovery + WAN Relay fallback)                         │
│  • ControlSigner (HMAC-SHA256 canonical JSON)                                          │
│  • Screens: Pairing (QR/Text), Chat & Prompt Feed, Task Notifications & Approvals      │
│  • Alerts: 3×3 PixelMotion (Skia), 48kHz PCM Chiptune, Haptics, Local Notifications    │
└────────────────────────────────────────────────────────────────────────────────────────┘
```

### Antigravity Contracts (Verified)
- **Hooks (`hooks.json`)**: Placed in `.agents/hooks.json` (workspace) or `~/.gemini/config/hooks.json` (global). Events: `SessionStart`, `PreToolUse`, `PostToolUse`, `PreInvocation`, `PostInvocation`, `Stop`.
- **Hook Input (`stdin`)**: camelCase JSON (`conversationId`, `hookEventName`, `workspacePaths`, `transcriptPath`, `modelName`, `lastUserInput`, `cwd`, `toolCall: { id, name, args }`, `stepIdx`).
- **`PreToolUse` Output (`stdout`)**: `{"decision": "allow" | "deny" | "ask" | "force_ask", "reason": "..."}`.
- **CLI Prompting**: `agy -p "<prompt>" --output-format stream-json [--conversation <id>] [--model <model>]` in target `cwd`.
- **IDE Prompting**: `POST http://$ANTIGRAVITY_LS_ADDRESS/product.v1.ConversationService/CreateConversation` with headers `Content-Type: application/json`, `Connect-Protocol-Version: 1`, `x-antigravity-csrf-token: $ANTIGRAVITY_CSRF_TOKEN`.

---

## 2. Repository Structure

```text
AgyPager/
├── desktop/                      # Swift Package (macOS 14+)
│   ├── Package.swift             # Targets: AgyShared, AgyCore, AgyHooks, AgyBridge
│   ├── Sources/
│   │   ├── AgyShared/            # Wire models, ControlSigner, ReplayGuard, ToolStepSanitizer, PixelMotion, ArcadeSounds
│   │   ├── AgyCore/              # TaskStore, TaskCatalog, AntigravityHookConfiguration, PromptDispatcher, WebSocketServer, RelayClient
│   │   ├── AgyHooks/             # Fast CLI binary (`agypager-hooks`)
│   │   └── AgyBridge/            # Menu bar app + QR pairing + Hook installer UI
│   └── Tests/                    # XCTest suites for Shared & Core
├── relay/                        # Lightweight Node.js WebSocket relay for "from anywhere" access
│   ├── server.mjs
│   └── test.mjs
├── mobile/                       # React Native app (TypeScript + iOS + Android)
│   ├── src/
│   │   ├── protocol/             # Wire types, ControlSigner, PhoneSession (LAN + Relay)
│   │   ├── render/               # PixelMotion + Skia 3×3 canvas
│   │   ├── alerts/               # TaskSoundTracker, PcmAudio bridge, Haptics, Local Notifications
│   │   └── screens/              # PairingScreen, ChatFeedScreen, TaskDetailModal
│   ├── ios/                      # Native modules: MdnsLocator, KeychainStore, PcmAudio
│   └── android/                  # Native modules: NsdLocator, EncryptedStore, AudioTrackPcm
├── protocol/fixtures/            # Canonical JSON fixtures shared across Swift, Node, & RN tests
└── scripts/                      # E2E test scripts
```

---

## 3. Phase-Wise Implementation Plan

### Phase 1: Shared Protocol, Security, & Fixtures (`AgyShared`)
**Goal**: Establish the wire contract, canonical JSON signing, replay protection, and step sanitization so Swift, Node, and React Native stay 100% compatible.
- **Deliverables**:
  - `protocol/fixtures/`: JSON vectors for `state-snapshot.json`, `agy-session-start.json`, `agy-pre-tool-use.json`, `control-prompt.json`, and `control-approve.json`.
  - `desktop/Package.swift` with `AgyShared` target.
  - `Domain.swift`: `AgentSource` (`.antigravityCLI`, `.antigravityIDE`), `AgentLifecycle` (`offline`, `idle`, `starting`, `running`, `waitingApproval`, `succeeded`, `interrupted`), `AgentActivity`, `TaskCapability` (`approve`, `deny`, `prompt`, `interrupt`), `TaskSnapshot` (with `lastAssistantMessage` / `latestStep` for chat feed), `SubagentSnapshot`.
  - `Protocol.swift`: `MessageEnvelope<StateSnapshotPayload>`, `SignedControlEnvelope`, `ControlAction` (`approve`, `deny`, `prompt`, `markRead`), `ControlSigner` (sorted keys, `withoutEscapingSlashes`, HMAC-SHA256), `ReplayGuard` (90s skew, 5m nonce TTL, monotonic `sequence`), `ToolStepSanitizer`.
  - `PairingPayload.swift`: `version`, `serviceID`, `host`, `port`, `relayURL` (optional), `secret`.
- **Verification Gate**:
  - `cd desktop && swift test --filter AgySharedTests` passes all encoding, canonical signing, sanitizer, and replay-attack rejection tests.
- **Git**: Commit & push to `master` with message `feat(protocol): add AgyShared wire models, HMAC signer, and replay guard`.

---

### Phase 2: Antigravity Hook CLI & Core State Engine (`AgyCore` + `AgyHooks`)
**Goal**: Capture live Antigravity CLI/IDE lifecycle events, hold `PreToolUse` for phone approval, and install/uninstall `hooks.json` safely.
- **Deliverables**:
  - `AntigravityHookPayload.swift`: Decode camelCase `stdin` (`SessionStart`, `PreToolUse`, `PostToolUse`, `PreInvocation`, `PostInvocation`, `Stop`).
  - `AntigravityHookConfiguration.swift`: Read, back up, merge, restore, and uninstall `"agypager"` entry in `~/.gemini/config/hooks.json` (global) and `<workspace>/.agents/hooks.json` (workspace).
  - `HookBridgeServer.swift`: Loopback TCP listener on `127.0.0.1:49361` holding `PreToolUse` sockets until phone approves/denies, writing `{"decision":"allow"}` or `{"decision":"deny","reason":"Denied from phone"}`.
  - `TaskStore.swift` & `TaskCatalog.swift`: Map Antigravity hook events to `TaskSnapshot`s, track `PendingRequest`, and persist non-sensitive state.
  - `AgyHooks/main.swift`: Minimal CLI binary reading `stdin`, forwarding to `127.0.0.1:49361` (5s fail-open timeout for non-blocking events; 1h timeout for gated `PreToolUse`).
- **Verification Gate**:
  - `cd desktop && swift test --filter AgyCoreTests` passes reducer, hook config backup/install/uninstall, and `HookBridgeServer` hold-and-resolve tests.
- **Git**: Commit & push to `master` with message `feat(core): add Antigravity hook CLI, TCP bridge server, and hooks.json installer`.

---

### Phase 3: Remote Prompt Dispatcher (`agy` CLI + IDE `ConversationService`)
**Goal**: Execute new prompts or continue existing conversations on the host Mac when triggered from the phone.
- **Deliverables**:
  - `PromptDispatcher.swift`:
    - **CLI Mode**: Spawns `agy -p "<prompt>" --output-format stream-json [--conversation <id>] [--model <model>]` in the requested `cwd`. Parses NDJSON output lines to update `TaskSnapshot.latestStep`, `lastAssistantMessage`, and completion status in real time.
    - **IDE Mode**: When `ANTIGRAVITY_LS_ADDRESS` & `ANTIGRAVITY_CSRF_TOKEN` are present, calls `POST /product.v1.ConversationService/CreateConversation` with `prompt: [{"text": ...}]`.
  - Wire `ControlAction.prompt` in `TaskCatalog` → `PromptDispatcher` → `ControlAckPayload`.
- **Verification Gate**:
  - Unit tests with a mock `agy` script verifying NDJSON streaming updates `TaskSnapshot` and `ControlAckPayload` returns `accepted`.
  - Live smoke test invoking `agy -p "Reply with OK" --output-format stream-json` via `PromptDispatcher`.
- **Git**: Commit & push to `master` with message `feat(prompt): add PromptDispatcher for agy CLI and IDE ConversationService`.

---

### Phase 4: Desktop Bridge Server, Anywhere Relay, & Menu Bar App (`AgyBridge` + `relay/`)
**Goal**: Expose the Bridge over LAN WebSocket + Bonjour AND over an outbound WSS Relay for "from anywhere" access, with a macOS menu bar UI.
- **Deliverables**:
  - `WebSocketServer.swift`: RFC 6455 WebSocket server on `:49362`, loopback `/pairing` JSON endpoint, and `_agypager._tcp` Bonjour advertisement (`id=<serviceID>`).
  - `relay/server.mjs`: Lightweight Node.js relay pairing `bridge` and `phone` rooms by `serviceID`, forwarding signed JSON frames without inspecting secrets.
  - `RelayClient.swift`: Outbound `URLSessionWebSocketTask` from `AgyBridge` to `relayURL` with auto-reconnect.
  - `AgyBridge`: macOS menu bar app showing live tasks, QR code + copyable pairing text (with LAN + Relay info), global/workspace `hooks.json` install toggles, and a simulator trigger.
- **Verification Gate**:
  - `scripts/e2e-local.mjs`: Starts `AgyBridge`, fetches `/pairing`, connects via WebSocket (both direct LAN and via `relay/server.mjs`), runs `agypager-hooks` (`SessionStart` → `PreToolUse` → signed `approve` → `Stop`), and sends a signed `prompt` control. Asserts 100% pass.
- **Git**: Commit & push to `master` with message `feat(bridge): add LAN WebSocket, Bonjour, WAN relay, and macOS menu bar UI`.

---

### Phase 5: React Native App Core & Native iOS/Android Bridges (`mobile/`)
**Goal**: Build the React Native foundation for iOS and Android with native modules for mDNS, secure storage, crypto, and audio.
- **Deliverables**:
  - Initialize React Native TypeScript project in `mobile/` (iOS + Android targets).
  - Native TurboModules (Swift for iOS, Kotlin for Android):
    - `MdnsLocator`: `NWBrowser` (iOS) / `NsdManager` (Android) for `_agypager._tcp` matching TXT `id`.
    - `SecureCredentialStore`: Keychain (iOS) / `EncryptedSharedPreferences` (Android) storing `PairingPayload` + monotonic `sequence`.
    - `PcmAudioEngine`: 48 kHz mono PCM playback (`AVAudioEngine` / `AudioTrack`).
  - TypeScript `ControlSigner` (HMAC-SHA256) & `PhoneSession` (LAN WebSocket → mDNS fallback → Relay WSS fallback).
- **Verification Gate**:
  - Jest unit tests verifying `ControlSigner` produces identical signatures to Swift `AgyShared` against `protocol/fixtures/`.
  - `PhoneSession` integration test against `relay/server.mjs` and mock Bridge.
- **Git**: Commit & push to `master` with message `feat(mobile): scaffold React Native app, iOS/Android native bridges, and PhoneSession`.

---

### Phase 6: Chat/Prompt UI, Notifications, Haptics, & Pixel Core (`mobile/`)
**Goal**: Deliver the mobile chat/prompt experience and proactive notification system on native iOS and Android.
- **Deliverables**:
  - `PairingScreen`: QR code scanner + paste pairing text.
  - `ChatFeedScreen`:
    - Live conversation list & assistant responses, auto-pinning tasks needing approval (`waitingApproval`).
    - Inline **Approve / Deny** buttons for `PreToolUse` requests.
    - **Prompt Composer** bar to start a new `agy`/IDE task (with workspace `cwd` & model picker) or reply to an existing conversation from anywhere.
    - Connection badge (`LAN` / `RELAY` / `OFFLINE`).
  - **Notifications & Alerts**:
    - `TaskSoundTracker` + 8-bit `ArcadeSounds` (`PcmAudioEngine`), suppressing sound on initial snapshot and respecting per-task mute.
    - Native haptics/vibration on `waitingApproval`, `succeeded`, and `interrupted`.
    - Local push notifications (`@notifee/react-native`) when app is backgrounded and an agent needs approval or finishes.
  - `PixelCoreCanvas`: `@shopify/react-native-skia` 3×3 pixel grid status indicator with 3-layer bloom and 60fps `Reanimated` loop.
- **Verification Gate**:
  - TypeScript typecheck (`npx tsc --noEmit`), Jest tests (`TaskSoundTracker`, `PhoneSession`, `ControlSigner`), and native builds (`xcodebuild` for iOS Simulator + `gradlew assembleDebug` for Android).
  - Full phone-to-Mac E2E test: pair → send prompt from phone → receive live updates → approve `PreToolUse` on phone → receive completion notification + chime.
- **Git**: Commit & push to `master` with message `feat(ui): add chat prompt UI, notifications, haptics, and Skia pixel core`.

---

## 4. Git & GitHub Workflow (Required for Every Phase)
1. Branch: `master` only.
2. Before every commit: run the phase's **Verification Gate** and ensure zero failures.
3. Commit message format: `<type>(<scope>): <short, clear description>`.
4. Push after each verified phase: `git push -u origin master`.
