import { describe, expect, it } from "vitest"
import type { BenchmarkRun } from "@/lib/api"
import { criticalT, judge, steps } from "@/lib/verdict"

let n = 0
const run = (avg: number, low: number, tweaks: string[] = [], game = "G", when = `2026-12-${String(10 + n++).padStart(2, "0")} 12:00`): BenchmarkRun =>
  ({ id: `r${n}`, game, label: "x", when, avgFps: avg, low1Fps: low, low01Fps: low, stutters: 0, latencyMs: 0, frameTimes: [], tweaks })

describe("judge", () => {
  it("cannot tell with one run on each side, and says to record twice", () => {
    const j = judge([run(100, 60)], [run(110, 70)])!
    expect(j.verdict).toBe("need-repeat")
    expect(j.noisePct).toBeNull()
    expect(j.text).toMatch(/Record each setup twice/)
  })
  it("calls a change inside the noise 'no measurable change'", () => {
    const j = judge([run(100, 60), run(104, 63)], [run(102, 61), run(105, 64)])!
    expect(j.verdict).toBe("no-change")
    expect(j.text).toMatch(/No measurable change/)
    expect(j.noisePct).toBeGreaterThan(0)
  })
  it("calls a clear rise 'better' and a clear drop 'worse'", () => {
    expect(judge([run(100, 60), run(101, 60.5)], [run(112, 70), run(113, 70.4)])!.verdict).toBe("better")
    expect(judge([run(100, 60), run(101, 60.5)], [run(90, 54), run(91, 54.3)])!.verdict).toBe("worse")
  })
  it("never calls a tiny change real however quiet the runs were", () => {
    const j = judge([run(100, 60), run(100, 60)], [run(100.8, 60.3), run(100.8, 60.3)])!
    expect(j.verdict).toBe("no-change")
  })
  it("says mixed when one number rises and another falls past the noise", () => {
    const j = judge([run(100, 60), run(101, 60.5)], [run(112, 50), run(113, 50.4)])!
    expect(j.verdict).toBe("mixed")
  })
  it("uses the noise of whichever side has two runs", () => {
    const j = judge([run(100, 60), run(101, 60.5), run(100.5, 60.2)], [run(112, 70)])!
    expect(j.verdict).toBe("better")
  })
  it("a noisy baseline hides a modest rise", () => {
    const j = judge([run(90, 55), run(110, 65)], [run(103, 61), run(107, 63)])!
    expect(j.verdict).toBe("no-change")
  })
  it("has nothing to judge without runs on both sides", () => {
    expect(judge([], [run(1, 1)])).toBeNull()
  })
})

function rng(seed: number) {
  return () => { seed = (seed + 0x6d2b79f5) | 0; let t = Math.imul(seed ^ (seed >>> 15), 1 | seed); t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t; return ((t ^ (t >>> 14)) >>> 0) / 4294967296 }
}
const gauss = (r: () => number) => Math.sqrt(-2 * Math.log(1 - r())) * Math.cos(2 * Math.PI * r())

describe("judge on pure noise", () => {
  it("rarely calls two runs of the same setup a real change", () => {
    for (const n of [2, 3, 5]) {
      const r = rng(1234 + n)
      let wrong = 0
      const trials = 4000
      for (let i = 0; i < trials; i++) {
        const side = () => Array.from({ length: n }, () => run(100 * (1 + 0.02 * gauss(r)), 60 * (1 + 0.02 * gauss(r))))
        const v = judge(side(), side())!.verdict
        if (v === "better" || v === "worse" || v === "mixed") wrong++
      }
      expect(wrong / trials, `${n} runs each`).toBeLessThanOrEqual(0.09)
    }
  })
  it("two noisy runs of the same setup are 'no measurable change'", () => {
    expect(judge([run(100, 60), run(103, 62)], [run(101, 61), run(104, 63)])!.verdict).toBe("no-change")
  })
  it("still sees a large real change with three runs each", () => {
    const j = judge([run(100, 60), run(101, 60.4), run(99.6, 59.8)], [run(112, 68), run(113, 68.5), run(111.5, 67.6)])!
    expect(j.verdict).toBe("better")
  })
  it("uses a higher bar when there are fewer runs", () => {
    expect(criticalT(2)).toBeGreaterThan(criticalT(4))
    expect(criticalT(4)).toBeGreaterThan(criticalT(40))
  })
})

describe("steps", () => {
  it("makes one step per change of tweaks and joins repeats into one setup", () => {
    const rs = [run(100, 60, []), run(101, 60.4, []), run(111, 70, ["a"]), run(112, 70.5, ["a"]), run(112, 70.4, ["a", "b"]), run(111.5, 70.1, ["a", "b"])]
    const s = steps(rs, "G")
    expect(s).toHaveLength(2)
    expect(s[0]).toMatchObject({ added: ["a"], removed: [] })
    expect(s[0].judgement.verdict).toBe("better")
    expect(s[1]).toMatchObject({ added: ["b"], removed: [] })
    expect(s[1].judgement.verdict).toBe("no-change")
  })
  it("lists every tweak that changed together, and removals", () => {
    const rs = [run(100, 60, ["a", "b"]), run(111, 70, ["c"])]
    const s = steps(rs, "G")
    expect(s[0].added).toEqual(["c"])
    expect(s[0].removed.sort()).toEqual(["a", "b"])
  })
  it("only looks at the chosen game and orders by time", () => {
    const rs = [run(111, 70, ["a"], "G", "2026-12-12 10:00"), run(100, 60, [], "G", "2026-12-11 10:00"), run(5, 5, ["z"], "Other", "2026-12-11 11:00")]
    const s = steps(rs, "G")
    expect(s).toHaveLength(1)
    expect(s[0].added).toEqual(["a"])
  })
  it("has no steps for a game with one setup", () => {
    expect(steps([run(1, 1), run(1, 1)], "G")).toEqual([])
  })
})
