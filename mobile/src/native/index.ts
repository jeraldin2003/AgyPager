import { NativeModules } from 'react-native';
import type { PairingPayload } from '../protocol/types';

export interface BridgeEndpoint {
  host: string;
  port: number;
}

export interface MdnsLocatorBridge {
  locate(serviceID: string, timeoutMs?: number): Promise<BridgeEndpoint | null>;
}

export interface SecureCredentialStoreBridge {
  loadPairing(): Promise<PairingPayload | null>;
  savePairing(pairing: PairingPayload): Promise<void>;
  clearPairing(): Promise<void>;
  reserveNextSequence(): Promise<number>;
  getOrCreateDeviceId(): Promise<string>;
}

export interface PcmAudioEngineBridge {
  playPcm(samples: number[], sampleRate: number): Promise<void>;
}

export interface HapticsBridge {
  trigger(kind: 'approval' | 'success' | 'error'): void;
}

export interface CryptoBridge {
  hmacSha256(keyBase64: string, message: string): Promise<string>;
}

const nativeMdns = NativeModules.AgyMdnsLocator as MdnsLocatorBridge | undefined;
const nativeStore = NativeModules.AgySecureCredentialStore as SecureCredentialStoreBridge | undefined;
const nativeAudio = NativeModules.AgyPcmAudioEngine as PcmAudioEngineBridge | undefined;
const nativeHaptics = NativeModules.AgyHaptics as HapticsBridge | undefined;
const nativeCrypto = NativeModules.AgyCrypto as CryptoBridge | undefined;

export const MdnsLocator: MdnsLocatorBridge = nativeMdns ?? {
  async locate() {
    return null;
  },
};

export const SecureCredentialStore: SecureCredentialStoreBridge = nativeStore ?? {
  async loadPairing() { return null; },
  async savePairing() {},
  async clearPairing() {},
  async reserveNextSequence() { return 1; },
  async getOrCreateDeviceId() { return 'dev-fallback'; },
};

export const PcmAudioEngine: PcmAudioEngineBridge = nativeAudio ?? {
  async playPcm() {},
};

export const Haptics: HapticsBridge = nativeHaptics ?? {
  trigger() {},
};

export const NativeCrypto: CryptoBridge = nativeCrypto ?? {
  async hmacSha256() {
    throw new Error('AgyCrypto native module is not linked');
  },
};
