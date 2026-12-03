#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MACOS_DIR="$ROOT_DIR/desktop/macos"
MOBILE_DIR="$ROOT_DIR/mobile"
SIMULATOR_NAME="${AGYPAGER_SIMULATOR:-iPhone 17 Pro}"
WS_PORT="${AGYPAGER_WS_PORT:-49362}"
HOOK_PORT="${AGYPAGER_HOOK_PORT:-49361}"
OPEN_XCODE="${1:-}"

BRIDGE_PID=""
METRO_PID=""

cleanup() {
  echo ""
  echo "[agypager] Stopping background services..."
  [[ -n "$METRO_PID" ]] && kill "$METRO_PID" 2>/dev/null || true
  [[ -n "$BRIDGE_PID" ]] && kill "$BRIDGE_PID" 2>/dev/null || true
}
trap cleanup EXIT INT TERM

echo "=== 1. Building macOS Bridge & Hook CLI ==="
cd "$MACOS_DIR"
swift build
BIN_DIR="$(swift build --show-bin-path)"
BRIDGE_BIN="$BIN_DIR/agypager-bridge"
HOOKS_BIN="$BIN_DIR/agypager-hooks"

echo "=== 2. Registering Antigravity Global Hook (~/.gemini/config/hooks.json) ==="
HOOKS_JSON="$HOME/.gemini/config/hooks.json"
mkdir -p "$(dirname "$HOOKS_JSON")"
node -e '
const fs = require("fs");
const hooksPath = process.argv[1];
const hooksBin = process.argv[2];
let root = {};
if (fs.existsSync(hooksPath)) {
  const raw = fs.readFileSync(hooksPath, "utf8");
  fs.writeFileSync(`${hooksPath}.agypager-backup-${Math.floor(Date.now() / 1000)}`, raw);
  try { root = JSON.parse(raw); } catch {}
}
const flat = [{ type: "command", command: hooksBin, timeout: 10 }];
root.agypager = {
  enabled: true,
  SessionStart: flat,
  PreInvocation: flat,
  PostInvocation: flat,
  Stop: flat,
  PreToolUse: [{ matcher: "*", hooks: [{ type: "command", command: `${hooksBin} --gate`, timeout: 3600 }] }],
  PostToolUse: [{ matcher: "*", hooks: flat }],
};
fs.writeFileSync(hooksPath, JSON.stringify(root, null, 2) + "\n");
' "$HOOKS_JSON" "$HOOKS_BIN"

echo "=== 3. Starting Local Bridge (connected to local agy CLI) ==="
"$BRIDGE_BIN" &
BRIDGE_PID=$!

for _ in {1..30}; do
  if curl -sf "http://127.0.0.1:${WS_PORT}/pairing" >/dev/null 2>&1; then
    break
  fi
  sleep 0.2
done

PAIRING_JSON="$(curl -sf "http://127.0.0.1:${WS_PORT}/pairing")"
echo "$PAIRING_JSON" | pbcopy
echo ""
echo "Pairing JSON (copied to clipboard — press Cmd+V in Simulator):"
echo "  $PAIRING_JSON"
echo ""

echo "=== 4. Preparing React Native iOS Project & Metro ==="
cd "$MOBILE_DIR"
# CocoaPods autolinking requires @react-native-community/cli in node_modules.
if [[ ! -d "node_modules" || ! -d "node_modules/@react-native-community/cli" ]]; then
  echo "[agypager] Installing mobile npm dependencies (incl. React Native CLI)..."
  npm install
fi

if [[ ! -d "ios/AgyPagerMobile.xcworkspace" ]]; then
  echo "[agypager] Bootstrapping Xcode project for mobile/ios/..."
  mkdir -p "$MOBILE_DIR/ios"
  if [[ ! -f "ios/Podfile" || ! -d "ios/AgyPagerMobile.xcodeproj" ]]; then
    TMP_RN="$(mktemp -d)"
    npx --yes @react-native-community/cli@20.2.0 init AgyPagerMobile \
      --directory "$TMP_RN/app" --skip-install --skip-git-init --version 0.88.1
    # Preserve checked-in native bridge sources under AgyPagerNative/.
    rsync -a --exclude 'AgyPagerNative' "$TMP_RN/app/ios/" "$MOBILE_DIR/ios/"
    rm -rf "$TMP_RN"
  fi
  echo "[agypager] Installing CocoaPods..."
  (cd "$MOBILE_DIR/ios" && pod install)
  echo ""
  echo "NOTE: First-time bootstrap created ios/AgyPagerMobile.xcworkspace."
  echo "If native modules are not yet in the Xcode target, drag mobile/ios/AgyPagerNative/ into the AgyPagerMobile target in Xcode."
fi

npx react-native start --reset-cache &
METRO_PID=$!
sleep 2

echo "=== 5. Launching on Xcode / iOS Simulator ($SIMULATOR_NAME) ==="
SIM_UDID="$(xcrun simctl list devices available -j \
  | node -e '
      const name = process.argv[1];
      const data = JSON.parse(require("fs").readFileSync(0, "utf8"));
      let match = null;
      for (const devices of Object.values(data.devices || {})) {
        for (const d of devices) {
          if (d.name === name && d.isAvailable !== false) {
            if (d.state === "Booted") { match = d; break; }
            if (!match) match = d;
          }
        }
        if (match && match.state === "Booted") break;
      }
      if (!match) process.exit(2);
      process.stdout.write(match.udid);
    ' "$SIMULATOR_NAME")" || {
  echo "[agypager] Error: simulator '$SIMULATOR_NAME' not found. Set AGYPAGER_SIMULATOR to an available device name."
  xcrun simctl list devices available
  exit 1
}
xcrun simctl boot "$SIM_UDID" 2>/dev/null || true

# Xcode 27+ replaced Simulator.app with DeviceHub.app (and moved it).
DEVELOPER_DIR="$(xcode-select -p)"
SIMULATOR_APP="$DEVELOPER_DIR/Applications/Simulator.app"
DEVICE_HUB_APP="$DEVELOPER_DIR/../Applications/DeviceHub.app"
if [[ -d "$SIMULATOR_APP" ]]; then
  open "$SIMULATOR_APP" --args -CurrentDeviceUDID "$SIM_UDID"
elif [[ -d "$DEVICE_HUB_APP" ]]; then
  open "devices://device/open?id=${SIM_UDID}"
else
  echo "[agypager] Warning: neither Simulator.app nor DeviceHub.app found; continuing with simctl only."
fi

if [[ "$OPEN_XCODE" == "--open-xcode" ]]; then
  open "$MOBILE_DIR/ios/AgyPagerMobile.xcworkspace"
  echo "Xcode opened. Press Cmd+R in Xcode to run on $SIMULATOR_NAME."
else
  npx react-native run-ios --simulator "$SIMULATOR_NAME"
fi

echo ""
echo "Bridge (PID $BRIDGE_PID) and Metro (PID $METRO_PID) are running."
echo "Test your local CLI agent in another terminal with: agy"
echo "Press Ctrl+C to stop."
wait
