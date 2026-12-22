import { describe, expect, it } from "vitest"
import { afterglow, aliasNumber, blipAngle, blipPoint, blipRadius, ripplePhase, sweepAngle, SWEEP_SECONDS } from "./radarGeometry"

describe("radar geometry", () => {
  it("reads the number of an alias and spreads neighbours apart", () => {
    expect(aliasNumber("network-12")).toBe(12)
    expect(aliasNumber("nope")).toBe(0)
    const gap = Math.abs(blipAngle("network-2") - blipAngle("network-3"))
    expect(Math.min(gap, 360 - gap)).toBeGreaterThan(90)
  })
  it("keeps a network at the same angle however its signal changes", () => {
    const a = blipPoint("network-4", 80, 0, 0, 100)
    const b = blipPoint("network-4", 20, 0, 0, 100)
    expect(Math.atan2(a.x, -a.y)).toBeCloseTo(Math.atan2(b.x, -b.y), 6)
  })
  it("puts strong signals near the centre and weak ones near the rim, inside the dial", () => {
    expect(blipRadius(100)).toBeLessThan(blipRadius(50))
    expect(blipRadius(50)).toBeLessThan(blipRadius(0))
    expect(blipRadius(-30)).toBe(blipRadius(0))
    expect(blipRadius(400)).toBe(blipRadius(100))
    expect(blipRadius(0)).toBeLessThanOrEqual(0.95)
  })
  it("turns once every SWEEP_SECONDS", () => {
    expect(sweepAngle(0)).toBe(0)
    expect(sweepAngle(SWEEP_SECONDS * 500)).toBeCloseTo(180)
    expect(sweepAngle(SWEEP_SECONDS * 1000)).toBeCloseTo(0)
  })
  it("glows brightest as the sweep passes and fades until it returns", () => {
    expect(afterglow(90, 90)).toBe(1)
    expect(afterglow(120, 90)).toBeGreaterThan(afterglow(200, 90))
    expect(afterglow(80, 90)).toBeLessThan(0.1)
    expect(afterglow(10, 350)).toBeGreaterThan(0.6)
  })
  it("keeps ripples in 0 to 1 and spaced apart", () => {
    for (const ms of [0, 700, 2400, 99999]) for (let k = 0; k < 3; k++) {
      const p = ripplePhase(ms, k, 3)
      expect(p).toBeGreaterThanOrEqual(0)
      expect(p).toBeLessThan(1)
    }
    expect(ripplePhase(0, 1, 3) - ripplePhase(0, 0, 3)).toBeCloseTo(1 / 3)
  })
})
