// A display frame-pacing meter. It works from the times at which this window is asked to draw (requestAnimationFrame),
// so it sees what the browser does, not what the monitor shows: a frame the monitor repeats or skips is invisible here.

/** Gaps longer than this are a hidden tab or a pause, and are left out. */
export const PAUSE_MS = 500
const KEEP = 4000
/** Fewest frames needed before a reading means anything. */
export const MIN_FRAMES = 60

/** The time one refresh takes, in ms. */
export const referenceMs = (hz: number) => 1000 / hz

const COMMON = [60, 75, 90, 120, 144, 165, 240, 360]

/** The usual refresh rate nearest to a reading, if it is within 3 percent of one. */
export function nearestRefresh(hz: number): string {
  const near = COMMON.reduce((a, b) => (Math.abs(b - hz) < Math.abs(a - hz) ? b : a))
  return Math.abs(near - hz) / near <= 0.03 ? `${near} Hz` : `about ${Math.round(hz)} Hz`
}

/** How many frames a camera shutter open for `seconds` catches at a given refresh rate. */
export const exposureCells = (seconds: number, hz: number) => Math.round(seconds * hz)

export interface PacingSummary {
  reports: number
  hz: number
  medianMs: number
  maxMs: number
  p99Ms: number
  /** Frames that took more than 1.5 refreshes. */
  late: number
  lateShare: number
}

export class FrameMeter {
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

  summary(): PacingSummary | null {
    const n = this.gaps.length
    if (n < MIN_FRAMES) return null
    const sorted = [...this.gaps].sort((a, b) => a - b)
    const median = sorted[Math.floor(n / 2)]
    const late = this.gaps.filter((g) => g > median * 1.5).length
    return { reports: n, hz: 1000 / median, medianMs: median, maxMs: sorted[n - 1], p99Ms: sorted[Math.min(n - 1, Math.floor(n * 0.99))], late, lateShare: late / n }
  }
}
