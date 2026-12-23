import { describe, expect, it } from "vitest"
import { skyAt } from "./sky"

describe("sky", () => {
  it("is bright at noon and dark at midnight, and windows only light up at night", () => {
    const noon = skyAt(0.5), night = skyAt(0)
    expect(noon.sun).toBeGreaterThan(night.sun + 1)
    expect(noon.night).toBe(0)
    expect(night.night).toBe(1)
    expect(noon.sunDir[1]).toBeGreaterThan(0.8)
    expect(night.sunDir[1]).toBeLessThan(0)
  })

  it("goes warm and low at sunrise and sunset", () => {
    for (const t of [0.25, 0.75]) {
      const s = skyAt(t)
      expect(s.sunDir[1]).toBeCloseTo(0, 1)
      expect(s.sunColor[0]).toBeGreaterThan(s.sunColor[2])
    }
  })

  it("changes smoothly all day", () => {
    let prev = skyAt(0)
    for (let i = 1; i <= 1000; i++) {
      const s = skyAt(i / 1000)
      expect(Math.abs(s.sun - prev.sun)).toBeLessThan(0.1)
      expect(Math.abs(s.hemi - prev.hemi)).toBeLessThan(0.05)
      for (let k = 0; k < 3; k++) { expect(Math.abs(s.top[k] - prev.top[k])).toBeLessThan(0.05); expect(Math.abs(s.horizon[k] - prev.horizon[k])).toBeLessThan(0.05) }
      prev = s
    }
  })

  it("wraps round: 1 is the same moment as 0", () => {
    expect(skyAt(1).sun).toBeCloseTo(skyAt(0).sun, 6)
    expect(skyAt(1.5).sun).toBeCloseTo(skyAt(0.5).sun, 6)
  })
})
