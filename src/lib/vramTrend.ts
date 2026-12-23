// Watches whole-PC graphics memory use over time and says if it keeps climbing. It uses the system-wide number only, never one
// program's counter (that one is known to mislead), so it can say memory is rising but never which program is holding it.

export const MIN_SPAN_MS = 30 * 60_000
const MIN_SAMPLES = 20
const KEEP = 2000
/** A climb must be at least this fast, in MB an hour, to be called rising. */
const RISING_MB_PER_HOUR = 200
/** ...and at least this much in total, so one jump is not a trend. */
const RISING_TOTAL_MB = 300

export type Verdict = "steady" | "rising" | "mixed"

export interface Trend {
  verdict: Verdict
  mbPerHour: number
  spanMinutes: number
  fromMb: number
  toMb: number
}

export class VramWatch {
  private t: number[] = []
  private v: number[] = []

  add(timeMs: number, usedMb: number) {
    this.t.push(timeMs); this.v.push(usedMb)
    if (this.t.length > KEEP) { this.t.shift(); this.v.shift() }
  }

  size() { return this.t.length }
  reset() { this.t = []; this.v = [] }

  trend(): Trend | null {
    const n = this.t.length
    if (n < MIN_SAMPLES || this.t[n - 1] - this.t[0] < MIN_SPAN_MS) return null
    const hours = this.t.map((x) => (x - this.t[0]) / 3_600_000)
    const mh = hours.reduce((a, b) => a + b, 0) / n
    const mv = this.v.reduce((a, b) => a + b, 0) / n
    let sxy = 0, sxx = 0, syy = 0
    for (let i = 0; i < n; i++) { sxy += (hours[i] - mh) * (this.v[i] - mv); sxx += (hours[i] - mh) ** 2; syy += (this.v[i] - mv) ** 2 }
    const slope = sxx === 0 ? 0 : sxy / sxx
    const r2 = sxx === 0 || syy === 0 ? 0 : (sxy * sxy) / (sxx * syy)
    const fromMb = this.v[0], toMb = this.v[n - 1]
    // Memory that grows and is then given back is normal; so is a single step up. Only a steady, mostly straight, unreleased climb counts.
    const peak = Math.max(...this.v)
    const gaveBack = peak - toMb > RISING_TOTAL_MB
    const rising = slope >= RISING_MB_PER_HOUR && toMb - fromMb >= RISING_TOTAL_MB && r2 >= 0.8 && !gaveBack
    const verdict: Verdict = rising ? "rising" : Math.abs(slope) < RISING_MB_PER_HOUR / 2 ? "steady" : "mixed"
    return { verdict, mbPerHour: slope, spanMinutes: Math.round((this.t[n - 1] - this.t[0]) / 60_000), fromMb, toMb }
  }
}
