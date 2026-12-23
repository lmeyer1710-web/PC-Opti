// Drive latency timeline: Windows' own disk counters, read every 30 seconds while the user has it on.
// Figures are milliseconds averaged over a 30 second interval, not single operations.

export interface Figures { intervals: number; medianMs: number | null; p95Ms: number | null; worstMs: number | null }
export interface SlowMoment { t: number; kind: "read" | "write"; ms: number }
export interface LatencyBucket { t: number; readP95Ms: number | null; writeP95Ms: number | null }
export interface DriveLatencyView { drive: string; read: Figures; write: Figures; slowest: SlowMoment[]; timeline: LatencyBucket[] }
export interface DriveLatencyStatus { enabled: boolean; problem: string | null }

const base = 1766400000
/** Sample for the browser only. The desktop app never shows this. */
export const sampleDriveLatency: DriveLatencyView[] = [
  {
    drive: "C:",
    read: { intervals: 410, medianMs: 0.4, p95Ms: 1.6, worstMs: 9.8 },
    write: { intervals: 120, medianMs: 0.6, p95Ms: 2.1, worstMs: 14.2 },
    slowest: [{ t: base + 5400, kind: "write", ms: 14.2 }, { t: base + 7200, kind: "read", ms: 9.8 }, { t: base + 1800, kind: "read", ms: 6.1 }],
    timeline: Array.from({ length: 24 }, (_, i) => ({ t: base + i * 3600, readP95Ms: i === 2 ? 9.8 : 1 + (i % 4) * 0.3, writeP95Ms: i === 1 ? 14.2 : i % 5 === 0 ? null : 1.4 + (i % 3) * 0.2 })),
  },
]

export const sampleDriveStatus: DriveLatencyStatus = { enabled: true, problem: null }

/** A figure, or a plain "No activity" when the drive was idle: never a made-up zero. */
export const msText = (v: number | null) => (v == null ? "No activity" : `${v.toFixed(1)} ms`)
