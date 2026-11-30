# AgyPager

**Control and monitor Antigravity CLI (`agy`) and Antigravity IDE from your phone — anywhere.**

AgyPager adapts the local-first architecture of [AgentPager](../AgentPager) specifically for **Google Antigravity** (`agy` CLI and Antigravity IDE), using:
- **Native Swift** (`AgentGrid` core pattern) for a fast hook CLI (`agypager-hooks`) and macOS desktop bridge (`agypager-bridge`)
- **React Native** (TypeScript + Skia + native Swift/Kotlin TurboModules) for the mobile terminal
- **Remote Relay / Tunnel** support so you can send prompts, monitor live agent steps, and approve/deny tool calls from anywhere — not just on your local Wi-Fi

See [IMPLEMENTATION_PLAN.md](IMPLEMENTATION_PLAN.md) for the complete, phase-by-phase engineering specification and test gates.
