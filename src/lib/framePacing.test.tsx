import { describe, expect, it } from "vitest"
import { FrameMeter, MIN_FRAMES, nearestRefresh, referenceMs, exposureCells } from "./framePacing"

const feed = (m: FrameMeter, gaps: number[]) => { let t = 1000; m.add(t); for (const g of gaps) { t += g; m.add(t) } }

describe("referenceMs", () => {
  it("gives the frame time for common refresh rates", () => {
    expect(referenceMs(60)).toBeCloseTo(16.67, 2)
    expect(referenceMs(144)).toBeCloseTo(6.94, 2)
    expect(referenceMs(240)).toBeCloseTo(4.17, 2)
  })
})

describe("nearestRefresh", () => {
  it("snaps a reading close to a usual rate", () => {
    expect(nearestRefresh(59.9)).toBe("60 Hz")
    expect(nearestRefresh(143.2)).toBe("144 Hz")
  })
  it("says 'about' when nothing is near", () => {
    expect(nearestRefresh(100)).toBe("about 100 Hz")
  })
})

describe("FrameMeter", () => {
  it("has no reading until it has enough frames", () => {
    const m = new FrameMeter()
    feed(m, Array(MIN_FRAMES - 5).fill(16.67))
    expect(m.summary()).toBeNull()
  })
  it("reads a steady 60 Hz with no late frames", () => {
    const m = new FrameMeter()
    feed(m, Array(200).fill(16.67))
    const s = m.summary()!
    expect(s.hz).toBeCloseTo(60, 0)
    expect(s.late).toBe(0)
  })
  it("counts a frame that took about two refreshes as late", () => {
    const m = new FrameMeter()
    const g = Array(200).fill(16.67); g[100] = 33.3; g[150] = 50
    feed(m, g)
    const s = m.summary()!
    expect(s.late).toBe(2)
    expect(s.maxMs).toBeCloseTo(50, 0)
  })
  it("leaves out gaps over half a second, such as a hidden tab", () => {
    const m = new FrameMeter()
    const g = Array(200).fill(16.67); g[50] = 4000
    feed(m, g)
    expect(m.summary()!.reports).toBe(199)
  })
  it("starts over on reset", () => {
    const m = new FrameMeter()
    feed(m, Array(200).fill(16.67)); m.reset()
    expect(m.summary()).toBeNull()
  })
})

describe("exposureCells", () => {
  it("is how many frames a camera shutter catches", () => {
    expect(exposureCells(1 / 10, 60)).toBe(6)
    expect(exposureCells(1 / 10, 144)).toBe(14)
  })
})
