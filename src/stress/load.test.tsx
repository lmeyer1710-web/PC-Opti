import { describe, expect, it } from "vitest"
import { LoadController, MAX_LEVEL, settingsFor } from "./load"

const feed = (c: LoadController, ms: number, n = 20) => { for (let i = 0; i < n; i++) c.record(ms) }

describe("load level", () => {
  it("asks for more work at every step up", () => {
    let prev = settingsFor(1)
    for (let l = 2; l <= MAX_LEVEL; l++) {
      const s = settingsFor(l)
      expect(s.pixelRatio).toBeGreaterThanOrEqual(prev.pixelRatio)
      expect(s.shadowSize).toBeGreaterThanOrEqual(prev.shadowSize)
      expect(s.passes).toBeGreaterThanOrEqual(prev.passes)
      prev = s
    }
    expect(settingsFor(1).passes).toBe(1)
    expect(settingsFor(MAX_LEVEL).passes).toBeGreaterThan(5)
    expect(settingsFor(MAX_LEVEL).pixelRatio).toBeLessThanOrEqual(2)
  })

  it("turns on ambient occlusion and bloom as the level rises, and never turns them off again", () => {
    expect(settingsFor(1).occlusion).toBe(false)
    expect(settingsFor(1).bloom).toBe(false)
    expect(settingsFor(8).occlusion).toBe(true)
    expect(settingsFor(12).bloom).toBe(true)
    for (let l = 2; l <= MAX_LEVEL; l++) {
      expect(Number(settingsFor(l).occlusion)).toBeGreaterThanOrEqual(Number(settingsFor(l - 1).occlusion))
      expect(Number(settingsFor(l).reflections)).toBeGreaterThanOrEqual(Number(settingsFor(l - 1).reflections))
      expect(Number(settingsFor(l).sharpReflections)).toBeLessThanOrEqual(Number(settingsFor(l).reflections))
      expect(Number(settingsFor(l).bloom)).toBeGreaterThanOrEqual(Number(settingsFor(l - 1).bloom))
    }
  })

  it("in auto mode raises the level while frames are quick, lowers it when they are slow, and holds in between", () => {
    const c = new LoadController(5)
    feed(c, 10); expect(c.level).toBe(6)
    feed(c, 40); expect(c.level).toBe(6)
    feed(c, 80); expect(c.level).toBe(5)
  })

  it("waits for a full batch of frames before changing anything", () => {
    const c = new LoadController(5)
    feed(c, 5, 19)
    expect(c.level).toBe(5)
  })

  it("stays between 1 and the top level", () => {
    const hi = new LoadController(MAX_LEVEL); feed(hi, 1); expect(hi.level).toBe(MAX_LEVEL)
    const lo = new LoadController(1); feed(lo, 500); expect(lo.level).toBe(1)
  })

  it("in manual mode only changes when asked", () => {
    const c = new LoadController(5)
    c.auto = false
    feed(c, 1, 100); expect(c.level).toBe(5)
    c.set(8); expect(c.level).toBe(8)
    c.set(99); expect(c.level).toBe(MAX_LEVEL)
  })
})

describe("debris cap", () => {
  it("is zero when off, fixed by name, and follows the level on auto", async () => {
    const { debrisCap, settingsFor } = await import("./load")
    expect(debrisCap("off", 30)).toBe(0)
    expect(debrisCap("heavy", 1)).toBe(2500)
    expect([debrisCap("auto", 10), debrisCap("auto", 11), debrisCap("auto", 21)]).toEqual([300, 1000, 2500])
    expect(settingsFor(15).debris).toBe(1000)
  })
})
