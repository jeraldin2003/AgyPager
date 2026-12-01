import { synthesizeCue, DEFAULT_SAMPLE_RATE } from '../src/alerts/ArcadeSounds';
import { TaskSoundTracker } from '../src/alerts/TaskSoundTracker';
import { pixelColorHex, samplePixelGrid } from '../src/render/PixelMotion';
import type { TaskSnapshot } from '../src/protocol/types';

function makeTask(id: string, lifecycle: TaskSnapshot['lifecycle'], isMuted = false): TaskSnapshot {
  return {
    id,
    source: 'antigravityCLI',
    projectName: 'AgyPager',
    title: 'Test Task',
    subagents: [],
    lifecycle,
    startedAt: 1000,
    updatedAt: 2000,
    isUnread: false,
    isPinned: false,
    isMuted,
    capabilities: ['prompt'],
  };
}

describe('TaskSoundTracker & ArcadeSounds', () => {
  test('suppresses initial baseline snapshot and prioritizes waitingApproval', () => {
    const tracker = new TaskSoundTracker();
    // Initial snapshot establishes baseline -> no sound
    expect(tracker.nextAlert([makeTask('t1', 'running')])).toBeNull();

    // Transition to waitingApproval + another to running -> inputRequired wins
    const alert = tracker.nextAlert([
      makeTask('t1', 'waitingApproval'),
      makeTask('t2', 'running'),
    ]);
    expect(alert?.cue).toBe('inputRequired');
    expect(alert?.task.id).toBe('t1');

    // Muted task does not trigger sound
    expect(tracker.nextAlert([makeTask('t1', 'succeeded', true)])).toBeNull();
  });

  test('synthesizes bounded 48kHz PCM samples', () => {
    const samples = synthesizeCue('taskComplete', DEFAULT_SAMPLE_RATE);
    expect(samples.length).toBeGreaterThan(10_000);
    for (const s of samples) {
      expect(s).toBeGreaterThanOrEqual(-1);
      expect(s).toBeLessThanOrEqual(1);
    }
  });

  test('PixelMotion maps lifecycle colors and 9-cell grid', () => {
    expect(pixelColorHex('waitingApproval')).toBe('#FDBA4A');
    expect(pixelColorHex('succeeded')).toBe('#4ADE80');
    const grid = samplePixelGrid('running', 1.2);
    expect(grid).toHaveLength(9);
  });
});
