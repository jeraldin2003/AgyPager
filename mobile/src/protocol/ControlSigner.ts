import type { ControlPayload, SignedControlEnvelope } from './types';

export type HmacSha256Fn = (keyBase64: string, message: string) => Promise<string> | string;

/**
 * Produces canonical JSON with sorted keys and unescaped forward slashes,
 * matching Swift's JSONEncoder([.sortedKeys, .withoutEscapingSlashes])
 * and .NET's SortedDictionary + UnsafeRelaxedJsonEscaping.
 */
export function canonicalControlPayloadJson(payload: ControlPayload): string {
  const ordered: Record<string, string> = {};
  const keys = (Object.keys(payload) as (keyof ControlPayload)[]).sort();
  for (const key of keys) {
    const val = payload[key];
    if (val !== undefined && val !== null) {
      ordered[key] = val;
    }
  }
  return JSON.stringify(ordered);
}

export function buildSigningString(envelope: Omit<SignedControlEnvelope, 'signature'>): string {
  const payloadText = canonicalControlPayloadJson(envelope.payload);
  return [
    String(envelope.version),
    envelope.messageId.toLowerCase(),
    String(envelope.sentAt),
    envelope.deviceId,
    String(envelope.sequence),
    envelope.nonce,
    envelope.type,
    payloadText,
  ].join('\n');
}

export async function signControlEnvelope(
  envelope: Omit<SignedControlEnvelope, 'signature'>,
  secretBase64: string,
  hmacSha256: HmacSha256Fn,
): Promise<SignedControlEnvelope> {
  const signingString = buildSigningString(envelope);
  const signature = await hmacSha256(secretBase64, signingString);
  return {
    ...envelope,
    signature,
  };
}
