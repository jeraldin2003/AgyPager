# AgyPager

**Control and monitor Antigravity CLI (`agy`) and Antigravity IDE from your phone — anywhere, on macOS and Windows.**

AgyPager adapts the local-first architecture of [AgentPager](../AgentPager) specifically for **Google Antigravity** (`agy` CLI and Antigravity IDE), using:
- **macOS Desktop (`Swift`)**: Fast hook CLI (`agypager-hooks`) and macOS menu bar bridge (`agypager-bridge`)
- **Windows Desktop (`.NET 8 / C#`)**: Native Windows Bridge (`AgyPager.Bridge`) + Core (`AgyPager.Core`) with system tray UI
- **React Native (`TypeScript` + native `iOS` & `Android`)**: Mobile chat/prompt terminal, live notifications, 8-bit chimes, and haptics
- **Remote Relay (`Node.js` WSS)**: Connect from anywhere, not just local Wi-Fi

See [IMPLEMENTATION_PLAN.md](IMPLEMENTATION_PLAN.md) for the complete, phase-by-phase engineering specification and test gates.
