import { describe, expect, it } from "vitest"
import { RESOLVE_FRAGMENT, SHARPEN_FRAGMENT, clampScale, halton, historyWeight, internalSize, jitter, upscaling } from "./upscale"

describe("render scale and upscaling", () => {
  it("spreads the camera nudges evenly inside a pixel", () => {
    expect(halton(1, 2)).toBe(0.5)
    expect(halton(2, 2)).toBe(0.25)
    expect(halton(1, 3)).toBeCloseTo(1 / 3)
    const seen = new Set<string>()
    for (let n = 0; n < 16; n++) {
      const [x, y] = jitter(n)
      expect(Math.abs(x)).toBeLessThanOrEqual(0.5); expect(Math.abs(y)).toBeLessThanOrEqual(0.5)
      seen.add(`${x.toFixed(3)},${y.toFixed(3)}`)
    }
    expect(seen.size).toBe(16)
    expect(jitter(16)).toEqual(jitter(0))
  })

  it("works out the size it draws at, and keeps the scale between half and full", () => {
    expect(internalSize(1920, 1080, 0.5)).toEqual([960, 540])
    expect(internalSize(1, 1, 0.5)).toEqual([1, 1])
    expect(clampScale(0.2)).toBe(0.5)
    expect(clampScale(3)).toBe(1)
    expect(clampScale(Number.NaN)).toBe(1)
  })

  it("does nothing at full size without blending, and keeps more history the smaller it draws", () => {
    expect(upscaling(1, false)).toBe(false)
    expect(upscaling(1, true)).toBe(true)
    expect(upscaling(0.67, false)).toBe(true)
    expect(historyWeight(0.5)).toBeGreaterThan(historyWeight(1))
    expect(historyWeight(0.5)).toBeLessThan(1)
  })

  it("trims the history to the colours around each pixel and follows the camera by depth", () => {
    expect(RESOLVE_FRAGMENT).toContain("toYCoCg")
    expect(RESOLVE_FRAGMENT).toContain("prevViewProj")
    expect(SHARPEN_FRAGMENT).toContain("amp")
  })
})
