import { describe, expect, it } from "vitest"
import { MIN_SPAN_MS, VramWatch } from "./vramTrend"

const MIN = 60_000
const fill = (w: VramWatch, minutes: number, f: (m: number) => number, step = 1) => {
  for (let m = 0; m <= minutes; m += step) w.add(m * MIN, f(m))
}

describe("VramWatch", () => {
  it("says nothing before there is half an hour of readings", () => {
    const w = new VramWatch()
    fill(w, 20, () => 4000)
    expect(w.trend()).toBeNull()
    expect(MIN_SPAN_MS).toBe(30 * MIN)
  })

  it("calls flat use steady", () => {
    const w = new VramWatch()
    fill(w, 60, (m) => 4000 + (m % 2) * 20)
    const t = w.trend()!
    expect(t.verdict).toBe("steady")
    expect(Math.abs(t.mbPerHour)).toBeLessThan(100)
  })

  it("flags a steady climb and gives the rate", () => {
    const w = new VramWatch()
    fill(w, 90, (m) => 3000 + m * 10) // 600 MB an hour
    const t = w.trend()!
    expect(t.verdict).toBe("rising")
    expect(t.mbPerHour).toBeGreaterThan(500)
    expect(t.mbPerHour).toBeLessThan(700)
  })

  it("does not flag a rise that was given back", () => {
    const w = new VramWatch()
    fill(w, 90, (m) => (m < 45 ? 3000 + m * 20 : 3900 - (m - 45) * 20))
    expect(w.trend()!.verdict).not.toBe("rising")
  })

  it("does not flag a single jump when a game starts", () => {
    const w = new VramWatch()
    fill(w, 90, (m) => (m < 30 ? 2000 : 6000))
    expect(w.trend()!.verdict).not.toBe("rising")
  })

  it("keeps only a bounded number of readings", () => {
    const w = new VramWatch()
    for (let i = 0; i < 5000; i++) w.add(i * 10_000, 4000)
    expect(w.size()).toBeLessThanOrEqual(2000)
  })

  it("starts over on reset", () => {
    const w = new VramWatch()
    fill(w, 60, () => 4000); w.reset()
    expect(w.trend()).toBeNull()
  })
})
