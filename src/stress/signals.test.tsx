import { describe, expect, it } from "vitest"
import { CYCLE, GREEN, YELLOW, lightFor } from "./signals"

describe("traffic lights", () => {
  it("never shows green or yellow to both directions at once", () => {
    for (let kx = 0; kx < 3; kx++) for (let ky = 0; ky < 3; ky++) for (let t = 0; t < CYCLE * 2; t += 0.25) {
      const a = lightFor("x", kx, ky, t), b = lightFor("y", kx, ky, t)
      expect(a === "red" || b === "red", `${kx},${ky} at ${t}`).toBe(true)
    }
  })

  it("gives each direction a green, then a yellow, then red, and repeats", () => {
    const seen: string[] = []
    for (let t = 0; t < CYCLE; t += 0.5) { const l = lightFor("x", 0, 0, t); if (seen[seen.length - 1] !== l) seen.push(l) }
    expect(seen.slice(0, 3)).toEqual(["green", "yellow", "red"])
    expect(lightFor("x", 0, 0, 0)).toBe(lightFor("x", 0, 0, CYCLE))
  })

  it("keeps each crossing on its own timing so a street of lights does not all change together", () => {
    const at = (kx: number, ky: number) => lightFor("x", kx, ky, 3)
    expect(new Set([at(0, 0), at(1, 0), at(0, 1), at(2, 2), at(3, 1)]).size).toBeGreaterThan(1)
  })

  it("has a green that lasts several seconds", () => {
    expect(GREEN).toBeGreaterThanOrEqual(6)
    expect(YELLOW).toBeGreaterThanOrEqual(1.5)
  })
})
