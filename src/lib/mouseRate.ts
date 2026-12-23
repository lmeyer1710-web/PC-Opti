// A mouse report-rate and jitter meter. It works from the times at which pointer reports arrive in this window, so it is
// what the window sees: Windows or the browser layer can batch reports, so it can read lower than the mouse really sends.

/** Longest gap that still counts as "moving". Longer ones are pauses and are left out. */
export const PAUSE_MS = 50
/** Gaps kept for the summary, newest last. */
const KEEP = 4000
/** Fewest gaps needed before a reading means anything. */
export const MIN_GAPS = 60

export interface RateSummary {
  /** Gaps measured. */
  reports: number
  /** Reports a second, from the typical gap. */
  hz: number
  medianGapMs: number
  minGapMs: number
  maxGapMs: number
  p99GapMs: number
  /** Gaps more than twice the typical one. */
  late: number
  lateShare: number
}

export class RateMeter {
  private gaps: number[] = []
  private last: number | null = null

  add(t: number) {
    if (this.last !== null) {
      const g = t - this.last
      if (g > 0 && g <= PAUSE_MS) { this.gaps.push(g); if (this.gaps.length > KEEP) this.gaps.shift() }
    }
    this.last = t
  }

  reset() { this.gaps = []; this.last = null }

  summary(): RateSummary | null {
    const n = this.gaps.length
    if (n < MIN_GAPS) return null
    const sorted = [...this.gaps].sort((a, b) => a - b)
    const median = sorted[Math.floor(n / 2)]
    const late = this.gaps.filter((g) => g > median * 2).length
    return { reports: n, hz: 1000 / median, medianGapMs: median, minGapMs: sorted[0], maxGapMs: sorted[n - 1], p99GapMs: sorted[Math.min(n - 1, Math.floor(n * 0.99))], late, lateShare: late / n }
  }
}

const COMMON = [125, 250, 500, 1000, 2000, 4000, 8000]

/** The usual polling rate nearest to a reading, if it is within 6 percent of one. */
export function bucketFor(hz: number): string {
  const near = COMMON.reduce((a, b) => (Math.abs(b - hz) < Math.abs(a - hz) ? b : a))
  return Math.abs(near - hz) / near <= 0.06 ? `${near} Hz` : `about ${Math.round(hz)} Hz`
}
