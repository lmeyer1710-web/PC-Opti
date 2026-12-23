import { describe, expect, it } from "vitest"
import { conditionsDiffer, judgeCapture, type CaptureConditions, type CaptureLike } from "@/lib/benchVerdict"

const cap = (cpu: number[], mem: number[]): CaptureLike => ({
  metrics: [
    { id: "cpu-single", label: "Processor, one core", unit: "million steps/s", values: cpu },
    { id: "memory-copy", label: "Memory copy", unit: "GB/s", values: mem },
  ],
})

describe("judgeCapture", () => {
  it("calls a change inside the noise no measurable change", () => {
    const j = judgeCapture(cap([100, 102, 98, 101, 99], [20, 20.2, 19.8, 20.1, 19.9]), cap([100.5, 101.5, 99, 100, 102], [20.1, 19.9, 20, 20.2, 19.8]))!
    expect(j.verdict).toBe("no-change")
    expect(j.text).toContain("not game fps")
  })

  it("calls a clear, quiet gain faster, and says which numbers moved", () => {
    const j = judgeCapture(cap([100, 100.5, 99.5, 100.2, 99.8], [20, 20, 20, 20, 20.1]), cap([112, 112.4, 111.6, 112.1, 111.9], [20, 20.1, 20, 20, 20]))!
    expect(j.verdict).toBe("better")
    expect(j.text).toContain("processor, one core +12")
    expect(j.text).not.toContain("memory copy +")
  })

  it("reports a clear loss as slower", () => {
    const j = judgeCapture(cap([100, 100.4, 99.6, 100.1, 99.9], [20, 20, 20, 20, 20.1]), cap([90, 90.3, 89.7, 90.1, 89.9], [20, 20.1, 20, 20, 20]))!
    expect(j.verdict).toBe("worse")
    expect(j.text).toContain("slower")
  })

  it("is mixed when one metric rose and another fell by more than noise", () => {
    const j = judgeCapture(cap([100, 100.4, 99.6, 100.1, 99.9], [20, 20.1, 19.9, 20, 20]), cap([112, 112.3, 111.7, 112.1, 111.9], [17, 17.1, 16.9, 17, 17]))!
    expect(j.verdict).toBe("mixed")
  })

  it("claims nothing from a single pass on either side", () => {
    const j = judgeCapture(cap([100], [20]), cap([130], [30]))!
    expect(j.verdict).toBe("need-repeat")
    expect(j.text).toContain("three or more passes")
  })

  it("returns null when the captures share nothing", () => {
    expect(judgeCapture({ metrics: [] }, cap([1, 2, 3], [1, 2, 3]))).toBeNull()
  })

  it("ignores a metric only one capture has (a disk test that was skipped)", () => {
    const withDisk: CaptureLike = { metrics: [...cap([100, 100.2, 99.8], [20, 20, 20.1]).metrics, { id: "disk-write", label: "Disk write", unit: "MB/s", values: [500, 501, 499] }] }
    const j = judgeCapture(withDisk, cap([100, 100.2, 99.8], [20, 20, 20.1]))!
    expect(j.metrics.map((m) => m.id)).toEqual(["cpu-single", "memory-copy"])
  })

  describe("conditions", () => {
    const withC = (c: CaptureConditions | null | undefined, fast = false): CaptureLike => ({
      ...(fast ? cap([112, 112.4, 111.6, 112.1, 111.9], [20, 20.1, 20, 20, 20]) : cap([100, 100.5, 99.5, 100.2, 99.8], [20, 20, 20, 20, 20.1])),
      conditions: c,
    })
    const ac = { powerSource: "ac", plan: "Balanced", batteryPercent: null, backgroundCpuPct: 3 } as const

    it("says conditions differed, with no numbers, when one run was on battery", () => {
      const j = judgeCapture(withC(ac), withC({ ...ac, powerSource: "battery", batteryPercent: 70 }, true))!
      expect(j.verdict).toBe("conditions-differ")
      expect(j.metrics).toEqual([])
      expect(j.text).toMatch(/^Conditions differed: one ran plugged in and the other on battery\./)
      expect(j.text).not.toMatch(/%|faster|slower/)
    })

    it("flags a different power plan, a very different battery charge and a very different background load", () => {
      expect(conditionsDiffer(ac, { ...ac, plan: "High performance" })).toEqual(["the power plan was different"])
      expect(conditionsDiffer(ac, { ...ac, plan: " balanced " })).toEqual([])
      const bat = { ...ac, powerSource: "battery", batteryPercent: 90 } as const
      expect(conditionsDiffer(bat, { ...bat, batteryPercent: 40 })).toEqual(["the battery charge was very different"])
      expect(conditionsDiffer(bat, { ...bat, batteryPercent: 80 })).toEqual([])
      expect(conditionsDiffer(ac, { ...ac, backgroundCpuPct: 40 })).toEqual(["other programs were using a different amount of the processor"])
      expect(conditionsDiffer(ac, { ...ac, backgroundCpuPct: 10 })).toEqual([])
    })

    it("never reads a missing condition as different, and says when conditions were unknown", () => {
      expect(conditionsDiffer(ac, { powerSource: null, plan: null, batteryPercent: null, backgroundCpuPct: null })).toEqual([])
      expect(conditionsDiffer(ac, null)).toEqual([])
      expect(conditionsDiffer(undefined, ac)).toEqual([])
      const j = judgeCapture(withC(undefined), withC(ac, true))!
      expect(j.verdict).toBe("better")
      expect(j.conditionsUnknown).toBe(true)
      expect(j.conditionsDiffered).toEqual([])
    })

    it("still gives the normal verdict when the conditions match", () => {
      const j = judgeCapture(withC(ac), withC(ac, true))!
      expect(j.verdict).toBe("better")
      expect(j.conditionsUnknown).toBe(false)
    })
  })
})
