import type { AgentLifecycle, TaskSnapshot } from '../protocol/types';
import type { ArcadeSoundCue } from './ArcadeSounds';

const CUE_PRIORITY: Record<ArcadeSoundCue, number> = {
  inputRequired: 400,
  taskComplete: 300,
  taskInterrupted: 200,
  taskAcknowledge: 100,
};

function cueForLifecycle(lifecycle: AgentLifecycle): ArcadeSoundCue | null {
  switch (lifecycle) {
    case 'running':
      return 'taskAcknowledge';
    case 'waitingApproval':
      return 'inputRequired';
    case 'succeeded':
      return 'taskComplete';
    case 'interrupted':
      return 'taskInterrupted';
    default:
      return null;
  }
}

export interface AlertEvent {
  cue: ArcadeSoundCue;
  task: TaskSnapshot;
}

/**
 * Tracks lifecycle transitions across snapshots.
 * First snapshot establishes baseline without firing alerts.
 */
export class TaskSoundTracker {
  private initialized = false;
  private previousLifecycles = new Map<string, AgentLifecycle>();

  reset(): void {
    this.initialized = false;
    this.previousLifecycles.clear();
  }

  nextAlert(tasks: TaskSnapshot[], enabled = true): AlertEvent | null {
    const nextMap = new Map<string, AgentLifecycle>();
    for (const t of tasks) {
      nextMap.set(t.id, t.lifecycle);
    }

    if (!this.initialized) {
      this.initialized = true;
      this.previousLifecycles = nextMap;
      return null;
    }

    let best: AlertEvent | null = null;
    if (enabled) {
      for (const task of tasks) {
        if (task.isMuted) continue;
        if (this.previousLifecycles.get(task.id) === task.lifecycle) continue;
        const cue = cueForLifecycle(task.lifecycle);
        if (!cue) continue;
        if (!best || CUE_PRIORITY[cue] > CUE_PRIORITY[best.cue] ||
            (CUE_PRIORITY[cue] === CUE_PRIORITY[best.cue] && task.updatedAt > best.task.updatedAt)) {
          best = { cue, task };
        }
      }
    }

    this.previousLifecycles = nextMap;
    return best;
  }
}
