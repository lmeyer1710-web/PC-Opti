// "Did this tweak help?" Compares benchmark runs before and after a change and says whether the difference is
// bigger than the normal run-to-run noise. It never promises fps: with one run per side it says it cannot tell.
import type { BenchmarkRun } from "@/lib/api"

export type Verdict = "better" | "worse" | "mixed" | "no-change" | "need-repeat"

export interface MetricResult {
  before: number
  after: number
  /** Percent change of the mean, positive means higher. */
  changePct: number
  /** True only when the change is bigger than the noise and big enough to matter. */
  significant: boolean
}

export interface Judgement {
  verdict: Verdict
  avg: MetricResult
  low1: MetricResult
  /** Typical run-to-run spread as a percent of the "before" average, or null when no side has two runs. */
  noisePct: number | null
  text: string
}

/** A change smaller than this is never called a difference, however quiet the runs were. */
export const MIN_EFFECT = 0.015
/** How many standard errors a change must exceed. */
const Z = 2

const mean = (v: number[]) => v.reduce((a, b) => a + b, 0) / v.length
const variance = (v: number[]) => { const m = mean(v); return v.reduce((a, b) => a + (b - m) ** 2, 0) / (v.length - 1) }

/** Pooled standard deviation of the sides that have at least two runs, or null if none does. */
function pooledSd(...sides: number[][]): number | null {
  const usable = sides.filter((s) => s.length >= 2)
  if (!usable.length) return null
  const dof = usable.reduce((a, s) => a + s.length - 1, 0)
  return Math.sqrt(usable.reduce((a, s) => a + variance(s) * (s.length - 1), 0) / dof)
}

function metric(before: number[], after: number[], sd: number | null): MetricResult {
  const b = mean(before), a = mean(after)
  const changePct = ((a - b) / b) * 100
  const se = sd === null ? Infinity : sd * Math.sqrt(1 / before.length + 1 / after.length)
  const significant = Math.abs(a - b) > Math.max(Z * se, MIN_EFFECT * b)
  return { before: b, after: a, changePct, significant }
}

const pct = (n: number) => `${Math.abs(n).toFixed(1)}%`

export function judge(before: BenchmarkRun[], after: BenchmarkRun[]): Judgement | null {
  if (!before.length || !after.length) return null
  const get = (runs: BenchmarkRun[], k: "avgFps" | "low1Fps") => runs.map((r) => r[k])
  const avgSd = pooledSd(get(before, "avgFps"), get(after, "avgFps"))
  const lowSd = pooledSd(get(before, "low1Fps"), get(after, "low1Fps"))
  const avg = metric(get(before, "avgFps"), get(after, "avgFps"), avgSd)
  const low1 = metric(get(before, "low1Fps"), get(after, "low1Fps"), lowSd)
  const noisePct = avgSd === null ? null : (avgSd / avg.before) * 100
  const moves = [avg, low1].filter((m) => m.significant)
  const up = moves.some((m) => m.changePct > 0)
  const down = moves.some((m) => m.changePct < 0)
  const verdict: Verdict = avgSd === null && lowSd === null ? "need-repeat" : up && down ? "mixed" : up ? "better" : down ? "worse" : "no-change"
  const noise = noisePct === null ? "" : ` Normal run-to-run noise here is about ${pct(noisePct)}.`
  const text =
    verdict === "need-repeat"
      ? `One run on each side cannot tell a real change from noise (average ${avg.changePct >= 0 ? "+" : "−"}${pct(avg.changePct)}). Record each setup twice to find out.`
      : verdict === "no-change"
        ? `No measurable change: the average moved ${avg.changePct >= 0 ? "+" : "−"}${pct(avg.changePct)} and the 1% low ${low1.changePct >= 0 ? "+" : "−"}${pct(low1.changePct)}, within noise.${noise}`
        : verdict === "better"
          ? `Measurably better: average ${avg.changePct >= 0 ? "+" : "−"}${pct(avg.changePct)}, 1% low ${low1.changePct >= 0 ? "+" : "−"}${pct(low1.changePct)}, more than noise.${noise}`
          : verdict === "worse"
            ? `Measurably worse: average ${avg.changePct >= 0 ? "+" : "−"}${pct(avg.changePct)}, 1% low ${low1.changePct >= 0 ? "+" : "−"}${pct(low1.changePct)}, more than noise.${noise}`
            : `Mixed: one number rose and another fell by more than noise (average ${avg.changePct >= 0 ? "+" : "−"}${pct(avg.changePct)}, 1% low ${low1.changePct >= 0 ? "+" : "−"}${pct(low1.changePct)}).${noise}`
  return { verdict, avg, low1, noisePct, text }
}

export interface Step {
  /** Tweaks that were turned on or off between the two setups. */
  added: string[]
  removed: string[]
  before: BenchmarkRun[]
  after: BenchmarkRun[]
  judgement: Judgement
}

const key = (r: BenchmarkRun) => [...r.tweaks].sort().join("|")

/**
 * One step for each change of tweak set in the game's runs, oldest first. Runs with the same tweaks in a row
 * are one setup, so a repeat run adds to it. When several tweaks changed together the step lists all of them:
 * it cannot say which one did it.
 */
export function steps(runs: BenchmarkRun[], game: string): Step[] {
  const mine = runs.filter((r) => r.game === game).sort((a, b) => a.when.localeCompare(b.when))
  const groups: BenchmarkRun[][] = []
  for (const r of mine) {
    const last = groups[groups.length - 1]
    if (last && key(last[0]) === key(r)) last.push(r)
    else groups.push([r])
  }
  const out: Step[] = []
  for (let i = 1; i < groups.length; i++) {
    const [b, a] = [groups[i - 1], groups[i]]
    const was = new Set(b[0].tweaks), now = new Set(a[0].tweaks)
    const judgement = judge(b, a)
    if (!judgement) continue
    out.push({ added: [...now].filter((t) => !was.has(t)), removed: [...was].filter((t) => !now.has(t)), before: b, after: a, judgement })
  }
  return out
}
