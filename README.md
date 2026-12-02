# AgyPager

**Control and monitor Antigravity CLI (`agy`) and Antigravity IDE from your phone — anywhere, on macOS and Windows.**

AgyPager adapts the local-first architecture of [AgentPager](../AgentPager) specifically for **Google Antigravity** (`agy` CLI and Antigravity IDE):
- **macOS Desktop (`Swift`)**: Fast hook CLI (`agypager-hooks`) and Bridge server (`agypager-bridge`)
- **Windows Desktop (`.NET 8 / C#`)**: Native Bridge (`AgyPager.Bridge`) + Core (`AgyPager.Core`) with `--hook` mode
- **Anywhere Relay (`Node.js`)**: Lightweight zero-dependency WebSocket relay (`relay/server.mjs`) for off-LAN access
- **Mobile (`React Native`)**: TypeScript app with native **iOS** and **Android** bridges (mDNS, Keychain/EncryptedPrefs, 48 kHz PCM audio, haptics), 3×3 pixel status core, chat/prompt composer, and inline `PreToolUse` Approve/Deny

---

## Prerequisites

- **macOS**: Xcode / Swift 6+ (`swift --version`), Node.js 20+ (`node --version`), Antigravity CLI (`agy`)
- **Windows**: .NET 8 SDK (or .NET 10 SDK with `DOTNET_ROLL_FORWARD=Major` on macOS for cross-testing)
- **Mobile**: Node.js 20+, Watchman, Xcode (for iOS), Android Studio / SDK (for Android)

---

## 1. Run & Test Desktop (macOS Swift)

```bash
cd desktop/macos

# Run all Swift unit tests (AgySharedTests + AgyCoreTests)
swift test

# Build agypager-bridge and agypager-hooks binaries
swift build
```

Run the Bridge server locally:
```bash
# Optional: set AGYPAGER_RELAY_URL=ws://localhost:49363 for remote access
swift run agypager-bridge
# Listens on WS :49362 (with /pairing HTTP endpoint) and Hook TCP :49361
```

Fetch the pairing JSON to paste into the mobile app:
```bash
curl -s http://127.0.0.1:49362/pairing
```

---

## 2. Run & Test Desktop (Windows .NET)

```bash
cd desktop/windows

# Build & run all .NET unit tests
# (On macOS with .NET 10 runtime, prefix with DOTNET_ROLL_FORWARD=Major)
dotnet build
dotnet test
```

Run the Windows Bridge:
```bash
dotnet run --project src/AgyPager.Bridge
```

---

## 3. Run & Test the Anywhere Relay (`relay/`)

```bash
# Run relay unit test
node relay/test.mjs

# Start the relay server (default port 49363)
PORT=49363 node relay/server.mjs
```

---

## 4. Run Full End-to-End Test (Bridge + Hooks + LAN WS + Relay + Prompt)

```bash
node scripts/e2e-local.mjs
```
This builds `agypager-bridge` and `agypager-hooks`, starts the Relay and Bridge, fetches `/pairing`, connects both a LAN phone and a Relay phone, fires `SessionStart` and gated `PreToolUse`, approves from the phone, and sends a remote `prompt` over the Relay.

---

## 5. Run & Test Mobile (React Native — iOS & Android)

```bash
cd mobile
npm install

# TypeScript check & Jest unit/integration tests
npm run typecheck
npm test

# Start Metro bundler
npm start
```

To run on a simulator/device (requires native Xcode / Android Studio setup):
```bash
npm run ios
npm run android
```

> See [USER_GUIDE.md](USER_GUIDE.md) for how to use AgyPager day-to-day, and [IMPLEMENTATION_PLAN.md](IMPLEMENTATION_PLAN.md) for the full phase-by-phase architecture and protocol details.
