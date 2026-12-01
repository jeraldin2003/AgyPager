import { createHmac } from 'node:crypto';
import { buildSigningString, signControlEnvelope } from '../src/protocol/ControlSigner';

const nodeHmacSha256 = (keyBase64: string, message: string) =>
  createHmac('sha256', Buffer.from(keyBase64, 'base64')).update(message).digest('base64');

describe('ControlSigner cross-platform parity', () => {
  test('matches Swift and .NET canonical signing string', async () => {
    const secretBase64 = Buffer.from('agypager-phase1-shared-secret-key').toString('base64');
    const unsigned = {
      version: 1,
      messageId: '11111111-2222-3333-4444-555555555555',
      type: 'control.request',
      sentAt: 1785067200000,
      deviceId: 'phone-fixture-01',
      sequence: 1,
      nonce: 'nonce-fixture-001',
      payload: {
        taskID: 'new',
        action: 'prompt' as const,
        value: 'Run tests',
        cwd: '/Users/dev/Projects/AgyPager',
        model: 'flash',
      },
    };

    expect(buildSigningString(unsigned)).toBe(
      '1\n11111111-2222-3333-4444-555555555555\n1785067200000\nphone-fixture-01\n1\nnonce-fixture-001\ncontrol.request\n{"action":"prompt","cwd":"/Users/dev/Projects/AgyPager","model":"flash","taskID":"new","value":"Run tests"}',
    );

    const signed = await signControlEnvelope(unsigned, secretBase64, nodeHmacSha256);
    expect(signed.signature.length).toBeGreaterThan(20);
  });
});
