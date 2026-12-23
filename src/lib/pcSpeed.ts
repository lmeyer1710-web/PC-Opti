// Real benchmark captures: processor, memory and disk timings. A synthetic test of this PC's raw speed, never game fps.
import type { CaptureLike } from "@/lib/benchVerdict"

export interface SpeedMetric { id: string; label: string; unit: string; values: number[]; mean: number; spreadPct: number; noisy: boolean }
export interface SpeedCapture extends CaptureLike { passes: number; threads: number; metrics: SpeedMetric[]; notes: string[]; label: string }
export interface SavedSpeed { id: string; when: string; label: string; tweaks: string[]; capture: SpeedCapture }
export interface SpeedProgress { pass: number; passes: number; stage: string }

export const SPEED_LABEL = "Synthetic test of this PC's raw speed. Not game fps."

const metric = (id: string, label: string, unit: string, values: number[], noisy = false): SpeedMetric => {
  const mean = values.reduce((a, b) => a + b, 0) / values.length
  const sd = Math.sqrt(values.reduce((a, b) => a + (b - mean) ** 2, 0) / Math.max(1, values.length - 1))
  return { id, label, unit, values, mean, spreadPct: (sd / mean) * 100, noisy }
}

/** Sample for the browser only. The desktop app never shows this. */
export const sampleSpeed: SavedSpeed[] = [
  { id: "s1", when: "2026-12-20 20:10", label: "Baseline", tweaks: [], capture: { passes: 5, threads: 16, notes: [], label: SPEED_LABEL, metrics: [
    metric("cpu-single", "Processor, one core", "million steps/s", [412, 409, 415, 411, 410]),
    metric("cpu-multi", "Processor, all cores", "million steps/s", [3380, 3402, 3391, 3365, 3398]),
    metric("memory-copy", "Memory copy", "GB/s", [21.2, 21.5, 21.1, 21.4, 21.3]),
    metric("disk-write", "Disk write (synced)", "MB/s", [1210, 1185, 1002, 1220, 1199], true),
  ] } },
  { id: "s2", when: "2026-12-21 18:40", label: "After tweaks", tweaks: ["power-throttling"], capture: { passes: 5, threads: 16, notes: ["Disk write varied by more than 5% between passes. Close other programs and run again."], label: SPEED_LABEL, metrics: [
    metric("cpu-single", "Processor, one core", "million steps/s", [421, 418, 424, 420, 419]),
    metric("cpu-multi", "Processor, all cores", "million steps/s", [3470, 3455, 3481, 3462, 3476]),
    metric("memory-copy", "Memory copy", "GB/s", [21.3, 21.4, 21.2, 21.5, 21.3]),
    metric("disk-write", "Disk write (synced)", "MB/s", [1195, 1010, 1188, 1202, 1190], true),
  ] } },
]

export const stageText: Record<string, string> = {
  "processor, one core": "Testing one processor core",
  "processor, all cores": "Testing all processor cores",
  memory: "Testing memory",
  disk: "Testing disk writes",
}
