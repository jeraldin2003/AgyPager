export type ArcadeSoundCue =
  | 'taskAcknowledge'
  | 'inputRequired'
  | 'taskComplete'
  | 'taskInterrupted';

export const DEFAULT_SAMPLE_RATE = 48_000;

function addPulse(
  out: number[],
  rate: number,
  freq: number,
  startSec: number,
  durSec: number,
  amp: number,
  attackSec: number,
  releaseSec: number,
) {
  const startIdx = Math.floor(startSec * rate);
  const endIdx = Math.min(out.length, Math.floor((startSec + durSec) * rate));
  const total = Math.max(1, endIdx - startIdx);
  for (let i = startIdx; i < endIdx; i++) {
    const t = (i - startIdx) / rate;
    const envIn = attackSec > 0 ? Math.min(1, t / attackSec) : 1;
    const rem = (endIdx - i) / rate;
    const envOut = releaseSec > 0 ? Math.min(1, rem / releaseSec) : 1;
    const env = Math.min(envIn, envOut);
    const phase = (t * freq) % 1;
    const wave = phase < 0.5 ? 1 : -1;
    out[i] += wave * amp * env * (total > 0 ? 1 : 0);
  }
}

export function synthesizeCue(cue: ArcadeSoundCue, sampleRate = DEFAULT_SAMPLE_RATE): number[] {
  const durationSec: Record<ArcadeSoundCue, number> = {
    taskAcknowledge: 0.22,
    inputRequired: 0.6,
    taskComplete: 0.9,
    taskInterrupted: 0.45,
  };
  const out = new Array<number>(Math.floor(durationSec[cue] * sampleRate)).fill(0);

  switch (cue) {
    case 'taskAcknowledge':
      addPulse(out, sampleRate, 987.76, 0.0, 0.055, 0.2, 0.004, 0.008);
      addPulse(out, sampleRate, 1318.51, 0.06, 0.12, 0.24, 0.008, 0.018);
      break;
    case 'inputRequired':
      addPulse(out, sampleRate, 523.25, 0.0, 0.1, 0.2, 0.005, 0.02);
      addPulse(out, sampleRate, 698.46, 0.1, 0.1, 0.22, 0.005, 0.02);
      addPulse(out, sampleRate, 698.46, 0.28, 0.1, 0.2, 0.005, 0.02);
      addPulse(out, sampleRate, 880.0, 0.38, 0.16, 0.22, 0.005, 0.03);
      break;
    case 'taskComplete':
      addPulse(out, sampleRate, 523.25, 0.0, 0.11, 0.2, 0.005, 0.02);
      addPulse(out, sampleRate, 659.25, 0.11, 0.11, 0.2, 0.005, 0.02);
      addPulse(out, sampleRate, 783.99, 0.22, 0.11, 0.22, 0.005, 0.02);
      addPulse(out, sampleRate, 1046.5, 0.34, 0.35, 0.24, 0.008, 0.06);
      break;
    case 'taskInterrupted':
      addPulse(out, sampleRate, 440.0, 0.0, 0.14, 0.22, 0.005, 0.02);
      addPulse(out, sampleRate, 329.63, 0.15, 0.22, 0.22, 0.005, 0.04);
      break;
  }

  return out.map((v) => Math.max(-1, Math.min(1, v * 1.5)));
}
