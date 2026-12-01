#!/usr/bin/env node

import assert from "node:assert/strict";
import { spawn, spawnSync } from "node:child_process";
import { createHmac, randomUUID } from "node:crypto";
import { chmodSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { createRelayServer } from "../relay/server.mjs";

const root = resolve(import.meta.dirname, "..");
const macosDir = join(root, "desktop/macos");
const wsPort = 49462;
const hookPort = 49461;
const relayPort = 49463;

setTimeout(() => {
  console.error("E2E global timeout");
  process.exit(1);
}, 15_000).unref();

console.log("[e2e] building swift targets...");

// Build agypager-bridge and agypager-hooks
const buildRes = spawnSync("swift", ["build"], { cwd: macosDir, encoding: "utf8" });
if (buildRes.status !== 0) {
  console.error(buildRes.stderr);
  process.exit(1);
}
const binPathRes = spawnSync("swift", ["build", "--show-bin-path"], { cwd: macosDir, encoding: "utf8" });
const binDir = binPathRes.stdout.trim();
const bridgeBin = join(binDir, "agypager-bridge");
const hooksBin = join(binDir, "agypager-hooks");
console.log("[e2e] built:", bridgeBin);

// Mock agy CLI script
const tempDir = mkdtempSync(join(tmpdir(), "agypager-e2e-"));
const mockAgy = join(tempDir, "mock-agy.sh");
writeFileSync(
  mockAgy,
  "#!/bin/sh\necho '{\"step\":\"Thinking\"}'\necho '{\"delta\":\"Remote prompt reply OK\"}'\n"
);
chmodSync(mockAgy, 0o755);

// Start Relay
const relay = createRelayServer();
await new Promise((r) => relay.listen(relayPort, "127.0.0.1", r));

// Start Bridge (strip host ANTIGRAVITY_LS_ADDRESS so CLI mock is used)
const bridgeEnv = {
  ...process.env,
  AGYPAGER_WS_PORT: String(wsPort),
  AGYPAGER_HOOK_PORT: String(hookPort),
  AGYPAGER_RELAY_URL: `ws://127.0.0.1:${relayPort}`,
  AGYPAGER_AGY_PATH: mockAgy,
};
delete bridgeEnv.ANTIGRAVITY_LS_ADDRESS;
delete bridgeEnv.ANTIGRAVITY_CSRF_TOKEN;

const bridge = spawn(bridgeBin, [], {
  env: bridgeEnv,
  stdio: ["ignore", "pipe", "pipe"],
});

await new Promise((resolveReady, rejectReady) => {
  const timer = setTimeout(() => rejectReady(new Error("Bridge startup timeout")), 5000);
  bridge.stderr.on("data", (chunk) => console.error("[bridge stderr]", chunk.toString()));
  bridge.stdout.on("data", (chunk) => {
    if (chunk.toString().includes("listening")) {
      clearTimeout(timer);
      resolveReady();
    }
  });
});

function signControl({ deviceId, sequence, payload, secretBase64 }) {
  const version = 1;
  const messageId = randomUUID().toLowerCase();
  const sentAt = Date.now();
  const nonce = randomUUID();
  const type = "control.request";
  const sortedPayload = {};
  for (const key of Object.keys(payload).sort()) {
    if (payload[key] !== undefined && payload[key] !== null) {
      sortedPayload[key] = payload[key];
    }
  }
  const canonicalPayload = JSON.stringify(sortedPayload);
  const signingString = [
    String(version),
    messageId,
    String(sentAt),
    deviceId,
    String(sequence),
    nonce,
    type,
    canonicalPayload,
  ].join("\n");

  const signature = createHmac("sha256", Buffer.from(secretBase64, "base64"))
    .update(signingString)
    .digest("base64");

  return JSON.stringify({
    version,
    messageId,
    type,
    sentAt,
    deviceId,
    sequence,
    nonce,
    payload: sortedPayload,
    signature,
  });
}

try {
  // 1. Fetch pairing
  console.log("[e2e] fetching /pairing...");
  const pairing = await fetch(`http://127.0.0.1:${wsPort}/pairing`).then((r) => r.json());
  console.log("[e2e] got pairing:", pairing.serviceID);
  assert.ok(pairing.serviceID);
  assert.ok(pairing.secret);

  // 2. Connect LAN phone + Relay phone
  console.log("[e2e] connecting WS...");
  const lanPhone = new WebSocket(`ws://127.0.0.1:${wsPort}`);
  const relayPhone = new WebSocket(
    `ws://127.0.0.1:${relayPort}/?role=phone&serviceId=${encodeURIComponent(pairing.serviceID)}`
  );
  lanPhone.addEventListener("error", (e) => console.error("[e2e] lanPhone error", e.error ?? e.message ?? e));
  relayPhone.addEventListener("error", (e) => console.error("[e2e] relayPhone error", e.message ?? e));
  await Promise.all([
    new Promise((r) => lanPhone.addEventListener("open", () => { console.log("[e2e] lanPhone open"); r(); }, { once: true })),
    new Promise((r) => relayPhone.addEventListener("open", () => { console.log("[e2e] relayPhone open"); r(); }, { once: true })),
  ]);
  console.log("[e2e] WS connected");

  const deviceId = `e2e-phone-${Date.now()}`;
  const convId = `conv-e2e-${Date.now()}`;

  // 3. Fire SessionStart hook
  console.log("[e2e] firing SessionStart...");
  const startRes = spawnSync(hooksBin, [], {
    env: { ...process.env, AGYPAGER_HOOK_PORT: String(hookPort) },
    input: JSON.stringify({
      conversationId: convId,
      hookEventName: "SessionStart",
      cwd: root,
      lastUserInput: "E2E Hook Test",
    }),
    encoding: "utf8",
  });
  assert.equal(startRes.status, 0);
  console.log("[e2e] SessionStart done");

  // 4. Fire gated PreToolUse hook asynchronously & approve from LAN phone
  const preToolProc = spawn(hooksBin, ["--gate"], {
    env: { ...process.env, AGYPAGER_HOOK_PORT: String(hookPort) },
    stdio: ["pipe", "pipe", "pipe"],
  });
  preToolProc.stdin.end(
    JSON.stringify({
      conversationId: convId,
      hookEventName: "PreToolUse",
      cwd: root,
      toolCall: { id: "t1", name: "run_command", args: { CommandLine: "echo test" } },
    })
  );

  await new Promise((resolveWaiting, rejectWaiting) => {
    const t = setTimeout(() => rejectWaiting(new Error("Did not see waitingApproval")), 4000);
    lanPhone.addEventListener("message", (evt) => {
      const msg = JSON.parse(evt.data);
      const task = msg.payload?.tasks?.find((x) => x.id === convId);
      if (task?.lifecycle === "waitingApproval") {
        clearTimeout(t);
        resolveWaiting();
      }
    });
  });

  lanPhone.send(
    signControl({
      deviceId,
      sequence: 1,
      payload: { taskID: convId, action: "approve" },
      secretBase64: pairing.secret,
    })
  );

  const hookDecision = await new Promise((resolveHook) => {
    let out = "";
    preToolProc.stdout.on("data", (d) => (out += d.toString()));
    preToolProc.on("close", () => resolveHook(out));
  });
  assert.ok(hookDecision.includes('"decision":"allow"'), `Unexpected hook output: ${hookDecision}`);

  // 5. Send remote prompt via Relay phone
  relayPhone.send(
    signControl({
      deviceId,
      sequence: 2,
      payload: { taskID: "new", action: "prompt", value: "Say OK", cwd: root, model: "flash" },
      secretBase64: pairing.secret,
    })
  );

  await new Promise((resolvePrompt, rejectPrompt) => {
    const t = setTimeout(() => rejectPrompt(new Error("Did not see remote prompt completion via relay")), 5000);
    relayPhone.addEventListener("message", (evt) => {
      const msg = JSON.parse(evt.data);
      const task = msg.payload?.tasks?.find((x) => x.lastAssistantMessage?.includes("Remote prompt reply OK"));
      if (task?.lifecycle === "succeeded") {
        clearTimeout(t);
        resolvePrompt();
      }
    });
  });

  lanPhone.close();
  relayPhone.close();
  console.log("E2E Local + Relay + Hook + Prompt verification PASSED!");
} finally {
  bridge.kill("SIGKILL");
  relay.closeAllConnections?.();
  relay.close();
  rmSync(tempDir, { recursive: true, force: true });
}
process.exit(0);
