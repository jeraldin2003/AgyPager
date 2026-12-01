import { signControlEnvelope, type HmacSha256Fn } from './ControlSigner';
import type {
  ControlAckPayload,
  ControlAction,
  MessageEnvelope,
  PairingPayload,
  StateSnapshotPayload,
} from './types';
import type { BridgeEndpoint, MdnsLocatorBridge, SecureCredentialStoreBridge } from '../native';

export type TransportMode = 'disconnected' | 'connecting' | 'lan' | 'relay';

export interface PhoneSessionState {
  pairing: PairingPayload | null;
  mode: TransportMode;
  snapshot: StateSnapshotPayload;
  lastError: string | null;
}

export interface WebSocketLike {
  readonly readyState: number;
  send(data: string): void;
  close(): void;
  addEventListener(type: 'open' | 'message' | 'close' | 'error', listener: (evt: any) => void): void;
}

export type WebSocketFactory = (url: string) => WebSocketLike;

export interface PhoneSessionDeps {
  store: SecureCredentialStoreBridge;
  mdns: MdnsLocatorBridge;
  hmacSha256: HmacSha256Fn;
  createWebSocket?: WebSocketFactory;
  makeUuid?: () => string;
  now?: () => number;
}

export class PhoneSession {
  private state: PhoneSessionState = {
    pairing: null,
    mode: 'disconnected',
    snapshot: { tasks: [], pendingRequests: [] },
    lastError: null,
  };
  private listeners = new Set<(s: PhoneSessionState) => void>();
  private socket: WebSocketLike | null = null;
  private retryCount = 0;
  private reconnectTimer: ReturnType<typeof setTimeout> | null = null;
  private stopped = false;

  private readonly createWebSocket: WebSocketFactory;
  private readonly makeUuid: () => string;
  private readonly now: () => number;

  constructor(private readonly deps: PhoneSessionDeps) {
    this.createWebSocket = deps.createWebSocket ?? ((url) => new WebSocket(url) as unknown as WebSocketLike);
    this.makeUuid = deps.makeUuid ?? (() => crypto.randomUUID());
    this.now = deps.now ?? (() => Date.now());
  }

  get currentState(): PhoneSessionState {
    return this.state;
  }

  subscribe(listener: (s: PhoneSessionState) => void): () => void {
    this.listeners.add(listener);
    listener(this.state);
    return () => this.listeners.delete(listener);
  }

  private emit(patch: Partial<PhoneSessionState>) {
    this.state = { ...this.state, ...patch };
    for (const listener of this.listeners) {
      listener(this.state);
    }
  }

  async start(): Promise<void> {
    this.stopped = false;
    const saved = await this.deps.store.loadPairing();
    if (saved) {
      this.emit({ pairing: saved });
      await this.connect();
    }
  }

  async pair(rawJson: string): Promise<boolean> {
    try {
      const parsed = JSON.parse(rawJson) as PairingPayload;
      if (parsed.version !== 1 || !parsed.serviceID || !parsed.host || !parsed.port || !parsed.secret) {
        this.emit({ lastError: 'Invalid pairing payload' });
        return false;
      }
      await this.deps.store.savePairing(parsed);
      this.retryCount = 0;
      this.emit({ pairing: parsed, lastError: null });
      await this.connect();
      return true;
    } catch {
      this.emit({ lastError: 'Malformed pairing JSON' });
      return false;
    }
  }

  async unpair(): Promise<void> {
    this.stop();
    await this.deps.store.clearPairing();
    this.emit({
      pairing: null,
      mode: 'disconnected',
      snapshot: { tasks: [], pendingRequests: [] },
      lastError: null,
    });
  }

  stop(): void {
    this.stopped = true;
    if (this.reconnectTimer) {
      clearTimeout(this.reconnectTimer);
      this.reconnectTimer = null;
    }
    this.socket?.close();
    this.socket = null;
  }

  async sendControl(
    taskID: string,
    action: ControlAction,
    opts?: { value?: string; cwd?: string; model?: string },
  ): Promise<boolean> {
    const pairing = this.state.pairing;
    if (!pairing || !this.socket || this.socket.readyState !== 1) {
      this.emit({ lastError: 'Not connected to bridge' });
      return false;
    }

    const deviceId = await this.deps.store.getOrCreateDeviceId();
    const sequence = await this.deps.store.reserveNextSequence();
    const envelope = await signControlEnvelope(
      {
        version: 1,
        messageId: this.makeUuid(),
        type: 'control.request',
        sentAt: this.now(),
        deviceId,
        sequence,
        nonce: this.makeUuid(),
        payload: {
          taskID,
          action,
          ...(opts?.value !== undefined ? { value: opts.value } : {}),
          ...(opts?.cwd !== undefined ? { cwd: opts.cwd } : {}),
          ...(opts?.model !== undefined ? { model: opts.model } : {}),
        },
      },
      pairing.secret,
      this.deps.hmacSha256,
    );

    this.socket.send(JSON.stringify(envelope));
    return true;
  }

  private async connect(): Promise<void> {
    if (this.stopped || !this.state.pairing) return;
    if (this.reconnectTimer) {
      clearTimeout(this.reconnectTimer);
      this.reconnectTimer = null;
    }
    this.socket?.close();

    const pairing = this.state.pairing;
    this.emit({ mode: 'connecting' });

    // After 2 failed LAN attempts, try mDNS rediscovery or Relay fallback
    let targetHost = pairing.host;
    let targetPort = pairing.port;
    let useRelay = false;

    if (this.retryCount >= 2) {
      const discovered: BridgeEndpoint | null = await this.deps.mdns.locate(pairing.serviceID, 3000);
      if (discovered) {
        targetHost = discovered.host;
        targetPort = discovered.port;
        const updated = { ...pairing, host: targetHost, port: targetPort };
        await this.deps.store.savePairing(updated);
        this.emit({ pairing: updated });
      } else if (pairing.relayURL) {
        useRelay = true;
      }
    }

    const url = useRelay && pairing.relayURL
      ? `${pairing.relayURL}${pairing.relayURL.includes('?') ? '&' : '?'}role=phone&serviceId=${encodeURIComponent(pairing.serviceID)}`
      : `ws://${targetHost}:${targetPort}`;

    const ws = this.createWebSocket(url);
    this.socket = ws;

    ws.addEventListener('open', () => {
      if (this.socket !== ws) return;
      this.retryCount = 0;
      this.emit({ mode: useRelay ? 'relay' : 'lan', lastError: null });
    });

    ws.addEventListener('message', (evt) => {
      if (this.socket !== ws) return;
      try {
        const msg = JSON.parse(String(evt.data)) as MessageEnvelope<unknown>;
        if (msg.type === 'state.snapshot') {
          this.emit({ snapshot: msg.payload as StateSnapshotPayload });
        } else if (msg.type === 'control.ack') {
          const ack = msg.payload as ControlAckPayload;
          if (ack.result !== 'accepted' && ack.reason) {
            this.emit({ lastError: ack.reason });
          }
        }
      } catch {
        // ignore malformed frames
      }
    });

    const handleDisconnect = () => {
      if (this.socket !== ws || this.stopped) return;
      this.socket = null;
      this.retryCount += 1;
      this.emit({ mode: 'disconnected' });
      const delayMs = Math.min(8000, 1000 * Math.pow(2, Math.min(3, this.retryCount - 1)));
      this.reconnectTimer = setTimeout(() => {
        void this.connect();
      }, delayMs);
    };

    ws.addEventListener('close', handleDisconnect);
    ws.addEventListener('error', handleDisconnect);
  }
}
