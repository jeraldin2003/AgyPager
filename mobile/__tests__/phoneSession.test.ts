import { spawn, type ChildProcess } from 'node:child_process';
import { createHmac } from 'node:crypto';
import { resolve } from 'node:path';
import { PhoneSession } from '../src/protocol/PhoneSession';
import type { PairingPayload } from '../src/protocol/types';
import type { MdnsLocatorBridge, SecureCredentialStoreBridge } from '../src/native';

const nodeHmacSha256 = (keyBase64: string, message: string) =>
  createHmac('sha256', Buffer.from(keyBase64, 'base64')).update(message).digest('base64');

function createMemoryStore(): SecureCredentialStoreBridge {
  let pairing: PairingPayload | null = null;
  let seq = 0;
  return {
    async loadPairing() { return pairing; },
    async savePairing(p) { pairing = p; },
    async clearPairing() { pairing = null; },
    async reserveNextSequence() { seq += 1; return seq; },
    async getOrCreateDeviceId() { return 'rn-test-device'; },
  };
}

describe('PhoneSession integration with Relay', () => {
  test('pairs, connects to relay, receives snapshot, and sends signed prompt', async () => {
    const port = 49563;
    const relayScript = resolve(__dirname, '../../relay/server.mjs');
    const relayProc: ChildProcess = spawn('node', [relayScript], {
      env: { ...process.env, PORT: String(port) },
      stdio: ['ignore', 'pipe', 'pipe'],
    });

    await new Promise<void>((resolveReady, rejectReady) => {
      const t = setTimeout(() => rejectReady(new Error('Relay startup timeout')), 4000);
      relayProc.stdout?.on('data', (chunk) => {
        if (chunk.toString().includes('listening')) {
          clearTimeout(t);
          resolveReady();
        }
      });
    });

    try {
      const bridgeWs = new WebSocket(`ws://127.0.0.1:${port}/?role=bridge&serviceId=svc-rn-1`);
      await new Promise<void>((r) => bridgeWs.addEventListener('open', () => r(), { once: true }));

      const mdns: MdnsLocatorBridge = { async locate() { return null; } };
      const session = new PhoneSession({
        store: createMemoryStore(),
        mdns,
        hmacSha256: nodeHmacSha256,
      });

      const secret = Buffer.from('agypager-phase1-shared-secret-key').toString('base64');
      const ok = await session.pair(JSON.stringify({
        version: 1,
        serviceID: 'svc-rn-1',
        host: '127.0.0.1',
        port: 1, // unreachable LAN port -> falls back to relayURL
        relayURL: `ws://127.0.0.1:${port}`,
        secret,
      }));
      expect(ok).toBe(true);

      await new Promise<void>((resolveConn, rejectConn) => {
        const t = setTimeout(() => rejectConn(new Error('Relay connection timeout')), 6000);
        const unsub = session.subscribe((s) => {
          if (s.mode === 'relay') {
            clearTimeout(t);
            unsub();
            resolveConn();
          }
        });
      });

      const gotControl = new Promise<any>((resolveMsg) => {
        bridgeWs.addEventListener('message', (e) => resolveMsg(JSON.parse(String(e.data))), { once: true });
      });

      const sent = await session.sendControl('new', 'prompt', { value: 'Hello from RN', model: 'flash' });
      expect(sent).toBe(true);

      const envelope = await gotControl;
      expect(envelope.payload.action).toBe('prompt');
      expect(envelope.payload.value).toBe('Hello from RN');
      expect(envelope.signature).toBeTruthy();

      session.stop();
      bridgeWs.close();
    } finally {
      relayProc.kill('SIGKILL');
    }
  }, 10000);
});
