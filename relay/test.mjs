import assert from "node:assert/strict";
import { createRelayServer } from "./server.mjs";

const server = createRelayServer();
await new Promise((resolve) => server.listen(0, "127.0.0.1", resolve));
const { port } = server.address();

try {
  const health = await fetch(`http://127.0.0.1:${port}/health`).then((r) => r.json());
  assert.equal(health.ok, true);

  const bridge = new WebSocket(`ws://127.0.0.1:${port}/?role=bridge&serviceId=svc-test`);
  const phone = new WebSocket(`ws://127.0.0.1:${port}/?role=phone&serviceId=svc-test`);

  await Promise.all([
    new Promise((r) => bridge.addEventListener("open", r, { once: true })),
    new Promise((r) => phone.addEventListener("open", r, { once: true })),
  ]);

  const phoneGot = new Promise((resolve) =>
    phone.addEventListener("message", (e) => resolve(e.data), { once: true })
  );
  bridge.send(JSON.stringify({ type: "state.snapshot", payload: { tasks: [] } }));
  assert.equal(JSON.parse(await phoneGot).type, "state.snapshot");

  const bridgeGot = new Promise((resolve) =>
    bridge.addEventListener("message", (e) => resolve(e.data), { once: true })
  );
  phone.send(JSON.stringify({ type: "control.request", payload: { action: "prompt" } }));
  assert.equal(JSON.parse(await bridgeGot).type, "control.request");

  bridge.close();
  phone.close();
  console.log("Relay test passed!");
} finally {
  server.close();
}
