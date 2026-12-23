import { describe, expect, it } from "vitest"
import { RateMeter, bucketFor } from "./mouseRate"

const feed = (m: RateMeter, start: number, gaps: number[]) => { let t = start; m.add(t); for (const g of gaps) { t += g; m.add(t) } return t }

describe("RateMeter", () => {
  it("says nothing until there is enough movement to measure", () => {
    const m = new RateMeter()
    feed(m, 0, Array(10).fill(1))
    expect(m.summary()).toBeNull()
  })

  it("reads a steady 1000 Hz mouse as 1000 Hz with no late reports", () => {
    const m = new RateMeter()
    feed(m, 0, Array(400).fill(1))
    const s = m.summary()!
    expect(Math.round(s.hz)).toBe(1000)
    expect(s.late).toBe(0)
    expect(s.maxGapMs).toBeCloseTo(1, 5)
  })

  it("reads 125 Hz and 500 Hz", () => {
    for (const hz of [125, 500]) {
      const m = new RateMeter()
      feed(m, 0, Array(400).fill(1000 / hz))
      expect(Math.round(m.summary()!.hz)).toBe(hz)
    }
  })

  it("ignores pauses in the movement: stopping to think is not a slow mouse", () => {
    const m = new RateMeter()
    let t = feed(m, 0, Array(200).fill(1))
    t = feed(m, t + 800, Array(200).fill(1))
    const s = m.summary()!
    expect(Math.round(s.hz)).toBe(1000)
    expect(s.late).toBe(0)
  })

  it("counts reports that arrive much later than the rest", () => {
    const m = new RateMeter()
    const gaps = Array(400).fill(1)
    gaps[100] = 9; gaps[250] = 7
    feed(m, 0, gaps)
    const s = m.summary()!
    expect(s.late).toBe(2)
    expect(s.maxGapMs).toBeCloseTo(9, 5)
    expect(s.lateShare).toBeCloseTo(2 / 400, 5)
  })

  it("keeps only the latest few thousand gaps", () => {
    const m = new RateMeter()
    feed(m, 0, Array(9000).fill(2))
    expect(m.summary()!.reports).toBeLessThanOrEqual(4000)
  })

  it("starts again when asked", () => {
    const m = new RateMeter()
    feed(m, 0, Array(100).fill(1)); m.reset()
    expect(m.summary()).toBeNull()
  })
})

describe("bucketFor", () => {
  it("names the nearest common polling rate, or says it is something else", () => {
    expect(bucketFor(995)).toBe("1000 Hz")
    expect(bucketFor(130)).toBe("125 Hz")
    expect(bucketFor(4010)).toBe("4000 Hz")
    expect(bucketFor(333)).toBe("about 333 Hz")
  })
})
