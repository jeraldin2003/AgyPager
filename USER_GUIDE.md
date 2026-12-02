# AgyPager User Guide

Use **AgyPager** to send prompts to **Antigravity CLI (`agy`)** and **Antigravity IDE** from your phone—at your desk over Wi-Fi (**LAN**) or from anywhere over the internet (**Relay**)—and get real-time alerts when an agent needs your approval or finishes a task.

---

## Step 1: Start the Anywhere Relay *(Optional — only needed outside your Wi-Fi)*

If you only use AgyPager on the same Wi-Fi network as your computer, skip to **Step 2**.

To connect from anywhere (cellular / another network), run the relay on a reachable server or machine:
```bash
PORT=49363 node relay/server.mjs
```
Keep its WebSocket URL handy (for example, `wss://your-relay-host` or `ws://<server-ip>:49363`).

---

## Step 2: Start the Desktop Bridge on Your Computer

Run the Bridge on the computer where Antigravity CLI (`agy`) or Antigravity IDE runs:

- **macOS**:
  ```bash
  cd desktop/macos
  # Omit AGYPAGER_RELAY_URL for LAN-only use
  AGYPAGER_RELAY_URL=ws://<relay-host>:49363 swift run agypager-bridge
  ```
- **Windows**:
  ```powershell
  cd desktop\windows
  $env:AGYPAGER_RELAY_URL = "ws://<relay-host>:49363"
  dotnet run --project src\AgyPager.Bridge
  ```

The Bridge listens locally for Antigravity hooks on port `49361` and for your phone on port `49362`.

---

## Step 3: Enable Antigravity Hooks (for Live Status & Phone Approvals)

To receive live tool-step updates and **Approve / Deny** prompts on your phone, register `agypager-hooks` in your Antigravity `hooks.json`:
- **Global** (all projects): `~/.gemini/config/hooks.json` (macOS) or `%USERPROFILE%\.gemini\config\hooks.json` (Windows)
- **Single workspace**: `<your-project>/.agents/hooks.json`

Add an `"agypager"` entry pointing to the built `agypager-hooks` binary (on macOS: `desktop/macos/.build/debug/agypager-hooks`; on Windows: `AgyPager.Bridge.exe --hook`):

```json
{
  "agypager": {
    "enabled": true,
    "SessionStart": [{ "type": "command", "command": "/path/to/agypager-hooks", "timeout": 10 }],
    "PreInvocation": [{ "type": "command", "command": "/path/to/agypager-hooks", "timeout": 10 }],
    "PostInvocation": [{ "type": "command", "command": "/path/to/agypager-hooks", "timeout": 10 }],
    "Stop": [{ "type": "command", "command": "/path/to/agypager-hooks", "timeout": 10 }],
    "PreToolUse": [
      {
        "matcher": "*",
        "hooks": [{ "type": "command", "command": "/path/to/agypager-hooks --gate", "timeout": 3600 }]
      }
    ],
    "PostToolUse": [
      {
        "matcher": "*",
        "hooks": [{ "type": "command", "command": "/path/to/agypager-hooks", "timeout": 10 }]
      }
    ]
  }
}
```
> **Tip**: Using `--gate` on `PreToolUse` pauses tool execution until you tap **Approve** or **Deny** on your phone. Remove `--gate` if you only want passive status notifications.

---

## Step 4: Pair Your Phone

1. On the computer running the Bridge, get your pairing JSON:
   ```bash
   curl -s http://127.0.0.1:49362/pairing
   ```
   *(If pairing over Wi-Fi from another device, make sure `"host"` in the JSON is your computer's LAN IP, e.g., `192.168.x.x`, instead of `127.0.0.1`.)*
2. Open the **AgyPager** app on your iPhone or Android phone.
3. Paste the pairing JSON into the text box and tap **Connect to Bridge**.

Your credentials and message sequence counter are saved securely on your device, so you stay paired across app restarts.

---

## Step 5: Using AgyPager on Your Phone

### Connection Status
The header badge shows how your phone is currently connected:
- **Green (`LAN`)**: Connected directly over local Wi-Fi (lowest latency).
- **Blue (`RELAY`)**: Connected from anywhere via the Relay server.
- **Red (`OFFLINE` / `DISCONNECTED`)**: Reconnecting automatically in the background.

### Sending a Prompt (Chat)
1. At the bottom **Prompt Composer**, check the **Target**:
   - **`New Conversation`** (default): Starts a fresh Antigravity CLI/IDE task.
   - **Tap any existing task card**: Selects that conversation ID so your next prompt continues it. Tap the selected card again to switch back to `New Conversation`.
2. Tap **`Model: flash`** to toggle between **`flash`** and **`pro`**.
3. Type your prompt and tap **Send**. Live steps and the assistant's response will stream into the feed.

### Approving or Denying Tool Calls
When an Antigravity agent hits a gated `PreToolUse` step:
- The task card automatically moves to the top with an amber border (`waitingApproval`).
- Your phone plays an 8-bit alert chime and vibrates (or sends a local notification if the app is in the background).
- Tap **Approve** to let the agent run the command/tool, or **Deny** to block it.

### Pixel Status Indicator
Each task card displays a 3×3 animated pixel core:
- **Chasing purple / orange / blue / teal**: Agent is running (`thinking`, `executing`, `testing`, `reading`).
- **Pulsing amber**: Waiting for your **Approve / Deny** decision.
- **Green checkmark**: Task finished (`succeeded`).
- **Slate X**: Task interrupted or offline.

### Sound & Unpairing
- Tap **`SFX ON` / `SFX OFF`** in the top bar to mute or unmute 8-bit chiptune notifications.
- Tap **Unpair** to disconnect and clear the saved pairing from your phone.

---

## Troubleshooting

- **Phone stays `DISCONNECTED` on Wi-Fi**: Check that `"host"` in your pairing JSON is your computer's LAN IP (not `127.0.0.1`) and that your firewall allows incoming TCP on port `49362`.
- **Remote prompt doesn't start `agy`**: Make sure `agy` is installed and on your `PATH` (or at `~/.local/bin/agy` on macOS).
- **No approval prompts appear**: Verify `hooks.json` is enabled and `PreToolUse` includes `--gate`.
