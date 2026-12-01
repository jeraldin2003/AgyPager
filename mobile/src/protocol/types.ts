export type AgentSource = 'antigravityCLI' | 'antigravityIDE';

export type AgentLifecycle =
  | 'offline'
  | 'idle'
  | 'starting'
  | 'running'
  | 'waitingApproval'
  | 'succeeded'
  | 'interrupted';

export type AgentActivity =
  | 'thinking'
  | 'reading'
  | 'searching'
  | 'editing'
  | 'executing'
  | 'testing'
  | 'browsing'
  | 'delegating';

export type TaskCapability = 'approve' | 'deny' | 'prompt' | 'interrupt';
export type ControlAction = 'approve' | 'deny' | 'prompt' | 'markRead';
export type ControlResult = 'accepted' | 'rejected' | 'expired';

export interface ControlPayload {
  taskID: string;
  action: ControlAction;
  value?: string;
  cwd?: string;
  model?: string;
}

export interface SubagentSnapshot {
  id: string;
  displayName: string;
  lifecycle: AgentLifecycle;
  activity?: AgentActivity;
  latestStep?: string;
  startedAt: number;
  updatedAt: number;
}

export interface TaskSnapshot {
  id: string;
  source: AgentSource;
  projectName: string;
  title: string;
  userPrompt?: string;
  latestStep?: string;
  lastAssistantMessage?: string;
  subagents: SubagentSnapshot[];
  lifecycle: AgentLifecycle;
  activity?: AgentActivity;
  startedAt: number;
  updatedAt: number;
  completedAt?: number;
  isUnread: boolean;
  isPinned: boolean;
  isMuted: boolean;
  capabilities: TaskCapability[];
}

export interface PendingRequest {
  taskID: string;
  kind: 'approval';
  summary?: string;
  options: string[];
}

export interface StateSnapshotPayload {
  tasks: TaskSnapshot[];
  focusedTaskID?: string;
  pendingRequests?: PendingRequest[];
}

export interface PairingPayload {
  version: number;
  serviceID: string;
  host: string;
  port: number;
  relayURL?: string;
  secret: string;
}

export interface MessageEnvelope<T> {
  version: number;
  messageId: string;
  type: string;
  sentAt: number;
  payload: T;
}

export interface SignedControlEnvelope {
  version: number;
  messageId: string;
  type: string;
  sentAt: number;
  deviceId: string;
  sequence: number;
  nonce: string;
  payload: ControlPayload;
  signature: string;
}

export interface ControlAckPayload {
  requestID: string;
  result: ControlResult;
  reason?: string;
}
