# AgyPager Implementation Plan

> **Scope**: Antigravity CLI (`agy`) and Antigravity IDE on **macOS & Windows**, paired with **React Native (native iOS & Android)**.
> **Core Features**:
> 1. **Chat / Prompt from anywhere**: Start new Antigravity conversations or continue existing ones from your phone (LAN or WAN Relay).
> 2. **Notifications & Approvals**: Real-time task lifecycle updates, `PreToolUse` Approve/Deny from phone, 8-bit chiptune sound cues, haptics/vibration, and mobile notifications.
>
> **Rule for Executing Agents**: Complete one phase at a time. Run every test in that phase's **Verification Gate** and confirm 100% pass before committing to `master` and pushing to GitHub. Do not invent APIs or fields not documented here or verified in the codebase.

---

## 1. System Architecture

```text
┌─────────────────────────────┐   hooks.json (stdin/stdout)   ┌──────────────────────────┐
│ Antigravity CLI / IDE       │ ────────────────────────────► │ Hook CLI                 │
│ (macOS & Windows)           │ ◄──────────────────────────── │ macOS: agypager-hooks    │
│  • hooks.json lifecycle     │   {"decision":"allow|deny"}   │ Win:   AgyPager.Bridge   │
│  • agy -p / --resume        │                               │        --hook            │
│  • ConversationService HTTP │                               └────────────┬─────────────┘
└──────────────▲──────────────┘                                            │ 127.0.0.1:49361
               │                                                           ▼
               │                                              ┌──────────────────────────┐
               │ prompt dispatch                              │ Desktop Bridge           │
               └──────────────────────────────────────────────┤ (macOS Swift / Win .NET) │
                                                              │  • HookBridgeServer      │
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
- **Hooks (`hooks.json`)**: Placed in `.agents/hooks.json` (workspace) or `~/.gemini/config/hooks.json` (`%USERPROFILE%\.gemini\config\hooks.json` on Windows). Events: `SessionStart`, `PreToolUse`, `PostToolUse`, `PreInvocation`, `PostInvocation`, `Stop`.
- **Hook Input (`stdin`)**: camelCase JSON (`conversationId`, `hookEventName`, `workspacePaths`, `transcriptPath`, `modelName`, `lastUserInput`, `cwd`, `toolCall: { id, name, args }`, `stepIdx`).
- **`PreToolUse` Output (`stdout`)**: `{"decision": "allow" | "deny" | "ask" | "force_ask", "reason": "..."}`.
- **CLI Prompting**: `agy -p "<prompt>" --output-format stream-json [--conversation <id>] [--model <model>]` in target `cwd` (via `/bin/sh` on macOS, `agy.exe` / PowerShell on Windows).
- **IDE Prompting**: `POST http://$ANTIGRAVITY_LS_ADDRESS/product.v1.ConversationService/CreateConversation` with headers `Content-Type: application/json`, `Connect-Protocol-Version: 1`, `x-antigravity-csrf-token: $ANTIGRAVITY_CSRF_TOKEN`.

---

## 2. Repository Structure

```text
AgyPager/
├── desktop/
│   ├── macos/                    # Swift Package (macOS 14+)
│   │   ├── Package.swift         # Targets: AgyShared, AgyCore, AgyHooks, AgyBridge
│   │   ├── Sources/              # Shared models, Core engine, Hook CLI, Menu Bar App
│   │   └── Tests/                # XCTest suites
│   └── windows/                  # .NET 8 Solution (Windows 10/11 x64)
│       ├── AgyPager.Windows.sln
│       ├── src/AgyPager.Core/    # Wire models, ProtocolSecurity, TaskCatalog, Hooks, PromptDispatcher
│       ├── src/AgyPager.Bridge/  # HookTcpServer, LanBridgeServer, RelayClient, Tray/WPF UI
│       └── tests/                # xUnit / dotnet test suites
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
├── protocol/fixtures/            # Canonical JSON fixtures shared across Swift, C#, Node, & RN tests
└── scripts/                      # E2E test scripts (macOS + Windows)
```

---

## 3. Phase-Wise Implementation Plan

### Phase 1: Shared Protocol, Security, & Fixtures (`macOS Swift` + `Windows .NET`)
**Goal**: Establish the exact wire contract, canonical JSON signing, replay protection, and step sanitization across both desktop platforms.
- **Deliverables**:
  - `protocol/fixtures/`: JSON vectors for `state-snapshot.json`, `agy-session-start.json`, `agy-pre-tool-use.json`, `control-prompt.json`, and `control-approve.json`.
  - **macOS (`desktop/macos/Sources/AgyShared/`)**: `Domain.swift`, `Protocol.swift` (`ControlSigner`, `ReplayGuard`), `PairingPayload.swift`, `ToolStepSanitizer.swift`.
  - **Windows (`desktop/windows/src/AgyPager.Core/`)**: `WireModels.cs`, `ProtocolSecurity.cs` (`ControlSigner`, `ReplayGuard`), `ToolStepSanitizer.cs`.
- **Verification Gate**:
  - `cd desktop/macos && swift test --filter AgySharedTests` passes all tests.
  - `cd desktop/windows && dotnet test` passes all `ProtocolSecurity` & fixture parity tests (confirming identical HMAC-SHA256 output to Swift).
- **Git**: Commit & push to `master` with message `feat(protocol): add Swift and .NET wire models, HMAC signer, and replay guard`.

---

### Phase 2: Antigravity Hook CLI & Core State Engine (`macOS` + `Windows`)
**Goal**: Capture live Antigravity CLI/IDE lifecycle events, hold `PreToolUse` for phone approval, and install/uninstall `hooks.json` safely on both OSes.
- **Deliverables**:
  - **macOS (`AgyCore` + `AgyHooks`)** & **Windows (`AgyPager.Core` + `AgyPager.Bridge --hook`)**:
    - `AntigravityHookPayload`: Decode camelCase `stdin` (`SessionStart`, `PreToolUse`, `PostToolUse`, `PreInvocation`, `PostInvocation`, `Stop`).
    - `AntigravityHookConfiguration`: Read, back up, merge, restore, and uninstall `"agypager"` entry in global `~/.gemini/config/hooks.json` (`%USERPROFILE%\.gemini\config\hooks.json`) and workspace `.agents/hooks.json`.
    - `HookBridgeServer` / `HookTcpServer`: Loopback TCP listener on `127.0.0.1:49361` holding `PreToolUse` sockets until phone approves/denies, writing `{"decision":"allow"}` or `{"decision":"deny","reason":"Denied from phone"}`.
    - `TaskStore` & `TaskCatalog`: Map Antigravity hook events to `TaskSnapshot`s, track `PendingRequest`, and persist non-sensitive state.
- **Verification Gate**:
  - `cd desktop/macos && swift test --filter AgyCoreTests` passes.
  - `cd desktop/windows && dotnet test` passes all reducer, `hooks.json` installer/backup, and TCP hold-and-resolve tests.
- **Git**: Commit & push to `master` with message `feat(core): add Antigravity hook CLI, TCP bridge, and hooks.json installers for macOS and Windows`.

---

### Phase 3: Remote Prompt Dispatcher (`agy` CLI + IDE `ConversationService`)
**Goal**: Execute new prompts or continue existing conversations on macOS or Windows when triggered from the phone.
- **Deliverables**:
  - `PromptDispatcher.swift` (macOS) & `PromptDispatcher.cs` (Windows):
    - **CLI Mode**: Spawns `agy -p "<prompt>" --output-format stream-json [--conversation <id>] [--model <model>]` in the requested `cwd` (handling macOS `PATH` / Windows `.exe` / `.cmd` resolution). Parses NDJSON output lines to update `TaskSnapshot.latestStep`, `lastAssistantMessage`, and completion status.
    - **IDE Mode**: Calls `POST http://$ANTIGRAVITY_LS_ADDRESS/product.v1.ConversationService/CreateConversation` with `prompt: [{"text": ...}]` when language server env vars are present.
  - Wire `ControlAction.prompt` in `TaskCatalog` → `PromptDispatcher` → `ControlAckPayload`.
- **Verification Gate**:
  - Unit tests on both macOS (`swift test`) and Windows (`dotnet test`) with mock `agy` scripts verifying NDJSON streaming updates `TaskSnapshot` and `ControlAckPayload`.
  - Live smoke test invoking `agy -p "Reply with OK" --output-format stream-json` via `PromptDispatcher`.
- **Git**: Commit & push to `master` with message `feat(prompt): add PromptDispatcher for agy CLI and IDE on macOS and Windows`.

---

### Phase 4: Desktop Bridge Servers, Anywhere Relay, & Tray UIs
**Goal**: Expose the Bridge over LAN WebSocket + mDNS AND over an outbound WSS Relay for "from anywhere" access, with native macOS Menu Bar and Windows System Tray UIs.
- **Deliverables**:
  - `relay/server.mjs`: Lightweight Node.js relay pairing `bridge` and `phone` rooms by `serviceID`, forwarding signed JSON frames without inspecting secrets.
  - **macOS (`AgyBridge`)**: `WebSocketServer` (`:49362` + `/pairing` + `_agypager._tcp` Bonjour), `RelayClient` (WSS), and macOS menu bar app (QR code, copy pairing text, `hooks.json` install/uninstall, simulator).
  - **Windows (`AgyPager.Bridge`)**: `LanBridgeServer` (`:49362` + `/pairing` + mDNS), `RelayClient` (WSS), and Windows WPF/System Tray app (QR code, network interface picker, `hooks.json` install/uninstall, simulator).
- **Verification Gate**:
  - `scripts/e2e-local.mjs`: Starts Bridge, fetches `/pairing`, connects via WebSocket (direct LAN + `relay/server.mjs`), runs hook CLI (`SessionStart` → `PreToolUse` → signed `approve` → `Stop`), and sends a signed `prompt` control. Asserts 100% pass.
  - `cd desktop/windows && dotnet build` succeeds.
- **Git**: Commit & push to `master` with message `feat(bridge): add LAN/Relay servers and macOS/Windows tray apps`.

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
  - Jest unit tests verifying `ControlSigner` produces identical signatures to Swift & C# against `protocol/fixtures/`.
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
  - Full phone-to-desktop E2E test: pair → send prompt from phone → receive live updates → approve `PreToolUse` on phone → receive completion notification + chime.
- **Git**: Commit & push to `master` with message `feat(ui): add chat prompt UI, notifications, haptics, and Skia pixel core`.

---

## 4. Git & GitHub Workflow (Required for Every Phase)
1. Branch: `master` only.
2. Before every commit: run the phase's **Verification Gate** and ensure zero failures.
3. Commit message format: `<type>(<scope>): <short, clear description>`.
4. Push after each verified phase: `git push -u origin master`.
