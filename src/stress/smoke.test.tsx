import { describe, expect, it } from "vitest"
import { Smoke, puffSize } from "./smoke"

const seeded = () => { let s = 5; return () => { s = (s * 1664525 + 1013904223) >>> 0; return s / 4294967296 } }

describe("smoke", () => {
  it("rises and drifts sideways while it lives", () => {
    const sm = new Smoke(50, seeded())
    sm.spawn({ x: 0, y: 1, z: 0 }, 10, 3)
    const y0 = sm.p[1]
    sm.step(1)
    expect(sm.n).toBe(10)
    expect(sm.p[1]).toBeGreaterThan(y0)
  })
  it("is gone once its life is over", () => {
    const sm = new Smoke(50, seeded())
    sm.spawn({ x: 0, y: 1, z: 0 }, 10, 3)
    for (let i = 0; i < 20; i++) sm.step(1)
    expect(sm.n).toBe(0)
  })
  it("never holds more than its cap, reusing the oldest", () => {
    const sm = new Smoke(8, seeded())
    sm.spawn({ x: 0, y: 1, z: 0 }, 30, 3)
    expect(sm.n).toBe(8)
  })
  it("puffs swell then thin out to nothing", () => {
    expect(puffSize(1, 0)).toBeLessThan(puffSize(1, 0.4))
    expect(puffSize(1, 0.4)).toBeGreaterThan(puffSize(1, 0.95))
    expect(puffSize(1, 1)).toBe(0)
  })
  it("short-lived puffs (flames) are gone sooner than smoke", () => {
    const sm = new Smoke(50, seeded())
    sm.spawn({ x: 0, y: 1, z: 0 }, 10, 1, 0.3)
    for (let i = 0; i < 14; i++) sm.step(0.1)
    expect(sm.n).toBe(0)
    const slow = new Smoke(50, seeded())
    slow.spawn({ x: 0, y: 1, z: 0 }, 10, 1)
    for (let i = 0; i < 14; i++) slow.step(0.1)
    expect(slow.n).toBe(10)
  })
})
