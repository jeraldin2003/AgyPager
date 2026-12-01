import type { AgentActivity, AgentLifecycle } from '../protocol/types';

export interface PixelSample {
  index: number;
  intensity: number;
  scale: number;
}

export function pixelColorHex(lifecycle: AgentLifecycle, activity?: AgentActivity): string {
  switch (lifecycle) {
    case 'waitingApproval':
      return '#FDBA4A';
    case 'succeeded':
      return '#4ADE80';
    case 'interrupted':
    case 'offline':
      return '#64748B';
    case 'idle':
      return '#5EEAD4';
    case 'starting':
      return '#A78BFA';
    case 'running':
      switch (activity) {
        case 'reading':
        case 'searching':
        case 'browsing':
          return '#5EEAD4';
        case 'editing':
          return '#818CF8';
        case 'executing':
          return '#FB923C';
        case 'testing':
          return '#60A5FA';
        default:
          return '#A78BFA';
      }
  }
}

const PERIMETER_ORDER = [0, 1, 2, 5, 8, 7, 6, 3];
const CHECK_ORDER = [6, 7, 5, 2];

export function samplePixelGrid(lifecycle: AgentLifecycle, elapsedSec: number): PixelSample[] {
  const samples: PixelSample[] = Array.from({ length: 9 }, (_, i) => ({
    index: i,
    intensity: 0.25,
    scale: 0.85,
  }));

  if (lifecycle === 'offline' || lifecycle === 'idle') {
    const pulse = 0.35 + 0.15 * Math.sin(elapsedSec * 2.0);
    samples[4] = { index: 4, intensity: pulse, scale: 0.95 };
    return samples;
  }

  if (lifecycle === 'waitingApproval') {
    const beat = 0.5 + 0.5 * Math.sin(elapsedSec * 6.0);
    for (const idx of [1, 3, 4, 5, 7]) {
      samples[idx] = { index: idx, intensity: 0.55 + 0.45 * beat, scale: 0.95 + 0.15 * beat };
    }
    return samples;
  }

  if (lifecycle === 'succeeded') {
    for (const idx of CHECK_ORDER) {
      samples[idx] = { index: idx, intensity: 0.95, scale: 1.0 };
    }
    return samples;
  }

  if (lifecycle === 'interrupted') {
    for (const idx of [0, 2, 4, 6, 8]) {
      samples[idx] = { index: idx, intensity: 0.75, scale: 0.92 };
    }
    return samples;
  }

  // running / starting: chasing perimeter
  const activeStep = Math.floor(elapsedSec * 7) % PERIMETER_ORDER.length;
  const activeIdx = PERIMETER_ORDER[activeStep];
  const trailIdx = PERIMETER_ORDER[(activeStep + PERIMETER_ORDER.length - 1) % PERIMETER_ORDER.length];
  samples[4] = { index: 4, intensity: 0.65, scale: 0.95 };
  samples[trailIdx] = { index: trailIdx, intensity: 0.6, scale: 0.95 };
  samples[activeIdx] = { index: activeIdx, intensity: 1.0, scale: 1.1 };
  return samples;
}
