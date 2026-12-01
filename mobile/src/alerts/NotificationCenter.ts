import { Haptics, PcmAudioEngine } from '../native';
import type { TaskSnapshot } from '../protocol/types';
import { DEFAULT_SAMPLE_RATE, synthesizeCue } from './ArcadeSounds';
import { TaskSoundTracker } from './TaskSoundTracker';

export interface LocalNotificationAdapter {
  notify(title: string, body: string, taskId: string): void;
}

export class NotificationCenter {
  private readonly tracker = new TaskSoundTracker();

  constructor(private readonly localNotifier?: LocalNotificationAdapter) {}

  reset(): void {
    this.tracker.reset();
  }

  async processSnapshot(
    tasks: TaskSnapshot[],
    opts: { soundEnabled: boolean; isBackgrounded: boolean },
  ): Promise<void> {
    const alert = this.tracker.nextAlert(tasks, true);
    if (!alert) return;

    if (opts.soundEnabled && !opts.isBackgrounded) {
      const samples = synthesizeCue(alert.cue, DEFAULT_SAMPLE_RATE);
      void PcmAudioEngine.playPcm(samples, DEFAULT_SAMPLE_RATE);
    }

    if (alert.cue === 'inputRequired') {
      Haptics.trigger('approval');
    } else if (alert.cue === 'taskComplete') {
      Haptics.trigger('success');
    } else if (alert.cue === 'taskInterrupted') {
      Haptics.trigger('error');
    }

    if (opts.isBackgrounded && this.localNotifier) {
      if (alert.cue === 'inputRequired') {
        this.localNotifier.notify(
          `Approval needed: ${alert.task.projectName}`,
          alert.task.latestStep ?? alert.task.title,
          alert.task.id,
        );
      } else if (alert.cue === 'taskComplete') {
        this.localNotifier.notify(
          `Finished: ${alert.task.projectName}`,
          alert.task.lastAssistantMessage ?? alert.task.title,
          alert.task.id,
        );
      } else if (alert.cue === 'taskInterrupted') {
        this.localNotifier.notify(
          `Interrupted: ${alert.task.projectName}`,
          alert.task.title,
          alert.task.id,
        );
      }
    }
  }
}
