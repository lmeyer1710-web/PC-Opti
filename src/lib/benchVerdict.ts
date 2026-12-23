// "Did it help?" for real benchmark captures. Each capture holds several passes per metric (processor, memory, disk),
// so the passes are the repeated runs the noise band is built from. Same rules as verdict.ts: a change must beat the
// run-to-run noise and be at least MIN_EFFECT, and with fewer than two passes on a side nothing is claimed.
// The words always say this is a synthetic test of raw speed, never game fps.
import { metric, pooledSd, type MetricResult, type Verdict } from "@/lib/verdict"

export interface CaptureMetric {
  id: string
  label: string
  unit: string
  values: number[]
}

/** What the PC was doing when a capture was taken (the Rust `Conditions`). Every field can be missing. */
export interface CaptureConditions {
  powerSource?: "ac" | "battery" | null
  plan?: string | null
  batteryPercent?: number | null
  backgroundCpuPct?: number | null
}

export interface CaptureLike {
  metrics: CaptureMetric[]
  conditions?: CaptureConditions | null
}

/** Background processor load that differs by at least this many points counts as different conditions. */
export const LOAD_GAP = 15
/** On battery, a charge that differs by at least this many points counts as different conditions. */
export const BATTERY_GAP = 30

/**
 * How two captures' conditions differ, in plain words, or an empty list. Only conditions known on both sides are
 * compared: an unknown one is never read as "the same" and never as "different".
 */
export function conditionsDiffer(a?: CaptureConditions | null, b?: CaptureConditions | null): string[] {
  if (!a || !b) return []
  const out: string[] = []
  if (a.powerSource && b.powerSource && a.powerSource !== b.powerSource) out.push("one ran plugged in and the other on battery")
  if (a.plan && b.plan && a.plan.trim().toLowerCase() !== b.plan.trim().toLowerCase()) out.push("the power plan was different")
  const onBattery = a.powerSource === "battery" && b.powerSource === "battery"
  if (onBattery && typeof a.batteryPercent === "number" && typeof b.batteryPercent === "number" && Math.abs(a.batteryPercent - b.batteryPercent) >= BATTERY_GAP) out.push("the battery charge was very different")
  if (typeof a.backgroundCpuPct === "number" && typeof b.backgroundCpuPct === "number" && Math.abs(a.backgroundCpuPct - b.backgroundCpuPct) >= LOAD_GAP) out.push("other programs were using a different amount of the processor")
  return out
}

/** A verdict from verdict.ts, or "conditions-differ" when the two captures cannot fairly be compared. */
export type JudgementVerdict = Verdict | "conditions-differ"

export interface MetricVerdict {
  id: string
  label: string
  unit: string
  result: MetricResult
  verdict: Verdict
}

export interface CaptureJudgement {
  verdict: JudgementVerdict
  metrics: MetricVerdict[]
  text: string
  /** How the conditions differed (empty unless verdict is "conditions-differ"). */
  conditionsDiffered: string[]
  /** True when either capture has no recorded conditions, so they could not be checked. */
  conditionsUnknown: boolean
}

const sign = (n: number) => (n >= 0 ? "+" : "−")
const pct = (n: number) => `${Math.abs(n).toFixed(1)}%`

/** Compares two captures metric by metric. Higher is better for every metric. Null if they share no metric. */
export function judgeCapture(before: CaptureLike, after: CaptureLike): CaptureJudgement | null {
  const out: MetricVerdict[] = []
  for (const b of before.metrics) {
    const a = after.metrics.find((m) => m.id === b.id)
    if (!a || !b.values.length || !a.values.length) continue
    const noise = pooledSd(b.values, a.values)
    const result = metric(b.values, a.values, noise)
    const verdict: Verdict = noise === null ? "need-repeat" : !result.significant ? "no-change" : result.changePct > 0 ? "better" : "worse"
    out.push({ id: b.id, label: b.label, unit: b.unit, result, verdict })
  }
  if (!out.length) return null
  const conditionsUnknown = !before.conditions || !after.conditions
  const differed = conditionsDiffer(before.conditions, after.conditions)
  if (differed.length) {
    // No numbers: a change measured under different conditions says nothing about the tweak.
    const text = `Conditions differed: ${differed.join("; ")}. Lathe does not compare these two runs. Run both again under the same conditions.`
    return { verdict: "conditions-differ", metrics: [], text, conditionsDiffered: differed, conditionsUnknown }
  }
  const up = out.filter((m) => m.verdict === "better")
  const down = out.filter((m) => m.verdict === "worse")
  const verdict: Verdict = out.every((m) => m.verdict === "need-repeat") ? "need-repeat" : up.length && down.length ? "mixed" : up.length ? "better" : down.length ? "worse" : "no-change"
  const list = (ms: MetricVerdict[]) => ms.map((m) => `${m.label.toLowerCase()} ${sign(m.result.changePct)}${pct(m.result.changePct)}`).join(", ")
  const tail = " This is a synthetic test of this PC's raw speed, not game fps."
  const text =
    verdict === "need-repeat"
      ? `Not enough passes on each side to tell a real change from noise. Run each setup with three or more passes.${tail}`
      : verdict === "no-change"
        ? `No measurable change: every number stayed within its normal run-to-run noise.${tail}`
        : verdict === "better"
          ? `Measurably faster: ${list(up)}, more than noise.${tail}`
          : verdict === "worse"
            ? `Measurably slower: ${list(down)}, more than noise.${tail}`
            : `Mixed: faster in ${list(up)}, slower in ${list(down)}, each more than noise.${tail}`
  return { verdict, metrics: out, text, conditionsDiffered: [], conditionsUnknown }
}
