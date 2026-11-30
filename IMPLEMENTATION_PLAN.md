# AgyPager Implementation Plan

> **Scope**: Antigravity CLI (`agy`) and Antigravity IDE **only**.
> **Core Goal**: Monitor live Antigravity agent sessions, approve/deny tool calls, and **send new or follow-up prompts from your phone to your Mac CLI/IDE from anywhere**.
> **Rule for Executing Agents**: Complete one phase at a time. Run every test listed in that phase's **Verification Gate** and confirm 100% pass before committing to `master` and pushing to GitHub. Do not invent APIs or fields not documented here or verified in the codebase.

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
                       │                   WAN (wss:// Relay / Tailscale)  │
                       ▼                                                   ▼
┌────────────────────────────────────────────────────────────────────────────────────────┐
│ AgyPager Mobile (React Native + TypeScript + Skia + Native Modules)                    │
│  • PhoneSession (LAN mDNS auto-discovery + WAN Relay fallback)                         │
│  • ControlSigner (HMAC-SHA256 canonical JSON)                                          │
│  • Screens: Pairing (QR/Text), Task Dashboard, Prompt Composer, Conversation Detail    │
│  • 3×3 PixelMotion (Skia) + 48kHz PCM Chiptune Audio (Native AVAudio / AudioTrack)     │
└────────────────────────────────────────────────────────────────────────────────────────┘
```

### Key Differences from AgentPager
1. **Antigravity-Only Integration**:
   - Replaces Codex/Claude hook installers with **Antigravity `hooks.json`** (`.agents/hooks.json` for workspace or `~/.gemini/config/hooks.json` for global).
   - Uses **camelCase** hook payloads (`conversationId`, `hookEventName`, `workspacePaths`, `transcriptPath`, `modelName`, `lastUserInput`, `cwd`, `toolCall: { id, name, args }`, `stepIdx`).
   - `PreToolUse` stdout decision contract: `{"decision": "allow" | "deny" | "ask" | "force_ask", "reason": "..."}`.
2. **Remote Prompting (`prompt.send`)**:
   - Mobile sends signed `control.request` with `action: "prompt"`, `taskID` (optional `conversationId` to resume, or `"new"`), `value` (prompt text), and optional `cwd` / `model`.
   - Desktop Bridge dispatches via:
     - **CLI (`agy`)**: `agy -p "<prompt>" --output-format stream-json [--conversation <id>] [--model <model>]` (in target `cwd`), streaming progress back to `TaskCatalog`.
     - **IDE / Running Language Server**: `POST http://$ANTIGRAVITY_LS_ADDRESS/product.v1.ConversationService/CreateConversation` (with `Connect-Protocol-Version: 1` and `x-antigravity-csrf-token`) when `ANTIGRAVITY_LS_ADDRESS` is available.
3. **Connect From Anywhere**:
   - **LAN Mode**: Direct WebSocket `ws://<lan-ip>:49362` with `_agypager._tcp` mDNS (`id=<serviceID>`).
   - **Anywhere Mode**: Outbound WSS connection from `agypager-bridge` to a lightweight **Relay Server** (`relay/`), or direct Tailscale/WireGuard IP. All control payloads remain **end-to-end HMAC-SHA256 signed** between Phone and Bridge; the Relay only forwards opaque frames.

---

## 2. Repository Structure

```text
AgyPager/
├── desktop/                      # Swift Package (macOS 14+)
│   ├── Package.swift             # Targets: AgyShared, AgyCore, AgyHooks, AgyBridge
│   ├── Sources/
│   │   ├── AgyShared/            # Wire models, ControlSigner, ReplayGuard, PixelMotion, ArcadeSounds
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
│   │   ├── domain/               # TaskDashboardProjector
│   │   ├── render/               # PixelMotion + Skia 3×3 canvas
│   │   ├── audio/                # PcmAudio bridge
│   │   └── screens/              # Pairing, Dashboard, PromptComposer, TaskDetail
│   ├── ios/                      # Native modules: MdnsLocator, KeychainStore, PcmAudio
│   └── android/                  # Native modules: NsdLocator, EncryptedStore, AudioTrackPcm
├── protocol/fixtures/            # Canonical JSON fixtures shared across Swift, Node, & RN tests
└── scripts/                      # E2E test scripts
```

---

## 3. Phase-Wise Implementation Plan

### Phase 1: Shared Protocol, Security, & Fixtures (`AgyShared`)
**Goal**: Establish the exact wire contract, canonical JSON signing, and replay protection so Swift, Node, and React Native stay 100% compatible.
- **Deliverables**:
  - `protocol/fixtures/`: JSON vectors for `state-snapshot.json`, `agy-session-start.json`, `agy-pre-tool-use.json`, `control-prompt.json`, and `control-approve.json`.
  - `desktop/Package.swift` with `AgyShared` target.
  - `Domain.swift`: `AgentSource` (`.antigravityCLI`, `.antigravityIDE`), `AgentLifecycle` (`offline`, `idle`, `starting`, `running`, `waitingApproval`, `succeeded`, `interrupted`), `AgentActivity`, `TaskCapability` (`approve`, `deny`, `prompt`, `interrupt`), `TaskSnapshot`, `SubagentSnapshot`.
  - `Protocol.swift`: `MessageEnvelope<StateSnapshotPayload>`, `SignedControlEnvelope`, `ControlAction` (`approve`, `deny`, `prompt`, `markRead`), `ControlSigner` (sorted keys, `withoutEscapingSlashes`, HMAC-SHA256), `ReplayGuard` (90s skew, 5m nonce TTL, monotonic `sequence`).
  - `PairingPayload.swift`: `version`, `serviceID`, `host`, `port`, `relayURL` (optional), `secret`.
- **Verification Gate**:
  - `cd desktop && swift test --filter AgySharedTests` passes all encoding, canonical signing, and replay-attack rejection tests.
- **Git**: Commit & push to `master` with message `feat(protocol): add AgyShared wire models, HMAC signer, and replay guard`.

---

### Phase 2: Antigravity Hook CLI & Core State Engine (`AgyCore` + `AgyHooks`)
**Goal**: Capture live Antigravity CLI/IDE lifecycle events, hold `PreToolUse` for phone approval, and install/uninstall `hooks.json` safely.
- **Deliverables**:
  - `AntigravityHookPayload.swift`: Decode camelCase `stdin` (`SessionStart`, `PreToolUse`, `PostToolUse`, `PreInvocation`, `PostInvocation`, `Stop`).
  - `AntigravityHookConfiguration.swift`: Read, back up, merge, and uninstall `"agypager"` entry in `~/.gemini/config/hooks.json` (global) and `<workspace>/.agents/hooks.json` (workspace).
  - `HookBridgeServer.swift`: Loopback TCP listener on `127.0.0.1:49361` holding `PreToolUse` sockets until phone approves/denies, writing `{"decision":"allow"}` or `{"decision":"deny","reason":"Denied from phone"}`.
  - `TaskStore.swift` & `TaskCatalog.swift`: Map Antigravity hook events to `TaskSnapshot`s, track `PendingRequest`, and persist non-sensitive state.
  - `AgyHooks/main.swift`: Minimal CLI binary reading `stdin`, forwarding to `127.0.0.1:49361` (5s fail-open timeout for non-blocking events; 1h timeout for gated `PreToolUse`).
- **Verification Gate**:
  - `cd desktop && swift test --filter AgyCoreTests` passes reducer, hook config backup/install/uninstall, and `HookBridgeServer` hold-and-resolve tests.
- **Git**: Commit & push to `master` with message `feat(core): add Antigravity hook CLI, TCP bridge server, and hooks.json installer`.

---

### Phase 3: Remote Prompt Dispatcher (`agy` CLI + IDE `ConversationService`)
**Goal**: Enable the Bridge to execute new prompts or continue existing conversations on the host Mac when triggered from the phone.
- **Deliverables**:
  - `PromptDispatcher.swift`:
    - **CLI Mode**: Spawns `/Users/jeraldin/.local/bin/agy` (or resolved `agy` on `PATH`) with `-p <prompt> --output-format stream-json [--conversation <id>] [--model <model>]` in the requested `cwd`. Parses NDJSON output lines to update `TaskSnapshot.latestStep` and completion status in real time.
    - **IDE Mode**: When `ANTIGRAVITY_LS_ADDRESS` & `ANTIGRAVITY_CSRF_TOKEN` are present, calls `POST /product.v1.ConversationService/CreateConversation` with `prompt: [{"text": ...}]`.
  - Wire `ControlAction.prompt` in `TaskCatalog` → `PromptDispatcher` → `ControlAckPayload`.
- **Verification Gate**:
  - Unit tests with a mock `agy` script verifying NDJSON streaming updates `TaskSnapshot` and `ControlAckPayload` returns `accepted`.
  - Live smoke test invoking `agy -p "Reply with OK" --output-format stream-json` via `PromptDispatcher`.
- **Git**: Commit & push to `master` with message `feat(prompt): add PromptDispatcher for agy CLI and IDE ConversationService`.

---

### Phase 4: Desktop Bridge Server, Anywhere Relay, & Menu Bar App (`AgyBridge` + `relay/`)
**Goal**: Expose the Bridge over LAN WebSocket + mDNS AND over an outbound WSS Relay for "from anywhere" access, with a macOS menu bar UI.
- **Deliverables**:
  - `WebSocketServer.swift`: RFC 6455 WebSocket server on `:49362`, loopback `/pairing` JSON endpoint, and `_agypager._tcp` Bonjour advertisement (`id=<serviceID>`).
  - `relay/server.mjs`: Zero-dependency (or `ws`) Node.js relay pairing `bridge` and `phone` rooms by `serviceID`, forwarding encrypted/signed JSON frames without inspecting secrets.
  - `RelayClient.swift`: Outbound `URLSessionWebSocketTask` from `AgyBridge` to `relayURL` with auto-reconnect.
  - `AgyBridge`: macOS menu bar app showing live tasks, QR code + copyable pairing text (with LAN + Relay info), global/workspace `hooks.json` install toggles, and a simulator trigger.
- **Verification Gate**:
  - `scripts/e2e-local.mjs`: Starts `AgyBridge`, fetches `/pairing`, connects via WebSocket (both direct LAN and via `relay/server.mjs`), runs `agypager-hooks` (`SessionStart` → `PreToolUse` → signed `approve` → `Stop`), and sends a signed `prompt` control. Asserts 100% pass.
- **Git**: Commit & push to `master` with message `feat(bridge): add LAN WebSocket, Bonjour, WAN relay, and macOS menu bar UI`.

---

### Phase 5: React Native Mobile App Core & Native Bridges (`mobile/`)
**Goal**: Build the React Native foundation with low-level native modules for mDNS, secure storage, crypto, and session management.
- **Deliverables**:
  - Initialize React Native TypeScript project in `mobile/`.
  - Native TurboModules (Swift for iOS, Kotlin for Android):
    - `MdnsLocator`: `_agypager._tcp` discovery matching TXT `id`.
    - `SecureCredentialStore`: Keychain / `EncryptedSharedPreferences` storing `PairingPayload` + monotonic `sequence`.
    - `PcmAudioEngine`: 48 kHz mono PCM playback (`AVAudioEngine` / `AudioTrack`).
  - TypeScript `ControlSigner` (HMAC-SHA256) & `PhoneSession` (LAN WebSocket → mDNS fallback → Relay WSS fallback).
- **Verification Gate**:
  - Jest unit tests verifying `ControlSigner` produces identical signatures to Swift `AgyShared` against `protocol/fixtures/`.
  - `PhoneSession` integration test against `relay/server.mjs` and mock Bridge.
- **Git**: Commit & push to `master` with message `feat(mobile): scaffold React Native app, native bridges, and PhoneSession`.

---

### Phase 6: Mobile UI, Prompt Composer, & Skia Pixel Engine
**Goal**: Deliver the full phone experience: pairing, live task monitoring, remote prompting, approval buttons, 3×3 pixel animation, and 8-bit sound cues.
- **Deliverables**:
  - `PairingScreen`: QR code scanner + paste pairing text.
  - `DashboardScreen`: Auto-prioritized task cards, inline **Approve / Deny** for `waitingApproval` tasks, subagent progress, and connection badge (`LAN` / `RELAY` / `OFFLINE`).
  - `PromptComposerScreen`: Pick workspace (`cwd`) or existing conversation ID, pick model (`flash`, `pro`), type or dictate prompt, and send from anywhere.
  - `PixelCoreCanvas`: `@shopify/react-native-skia` 3×3 pixel grid with 3-layer bloom and `Reanimated` 60fps loop.
  - `ArcadeSounds`: 8-bit chiptune synthesizer triggering `PcmAudioEngine` on lifecycle transitions.
- **Verification Gate**:
  - TypeScript typecheck (`npx tsc --noEmit`), Jest UI/projector tests, and iOS/Android build check (`xcodebuild` / `gradlew assembleDebug`).
  - Full phone-to-Mac E2E test: scan QR → send prompt from phone → watch live `agy` steps → approve `PreToolUse` on phone → see `succeeded` + hear chime.
- **Git**: Commit & push to `master` with message `feat(ui): add PromptComposer, TaskDashboard, Skia pixel core, and PCM audio`.

---

## 4. Git & GitHub Workflow (Required for Every Phase)
1. Branch: `master` only.
2. Before every commit: run the phase's **Verification Gate** and ensure zero failures.
3. Commit message format: `<type>(<scope>): <short, clear description>` (e.g., `feat(core): add Antigravity hook CLI and TCP bridge`).
4. Push after each verified phase: `git push -u origin master`.
