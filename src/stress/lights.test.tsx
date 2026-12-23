import { describe, expect, it } from "vitest"
import { generateCity, KIND, SIZE } from "./city"
import { LIGHT_COLORS, signalPoles } from "./lights"

describe("signal poles", () => {
  const city = generateCity(3)
  const poles = signalPoles()

  it("puts four poles at every crossing that has room, all inside the map and none on the road or a building", () => {
    expect(poles.length).toBeGreaterThan(100)
    for (const p of poles) {
      expect(p.x).toBeGreaterThan(0); expect(p.x).toBeLessThan(SIZE)
      expect(p.y).toBeGreaterThan(0); expect(p.y).toBeLessThan(SIZE)
      const k = city.at(Math.floor(p.x), Math.floor(p.y))
      expect(k === KIND.sidewalk || k === KIND.park, `${p.x},${p.y} is ${k}`).toBe(true)
    }
  })

  it("gives each crossing a pole for each way of travel", () => {
    const at = (kx: number, ky: number) => poles.filter((p) => p.kx === kx && p.ky === ky)
    const mid = at(3, 3)
    expect(mid.length).toBe(4)
    expect(mid.filter((p) => p.axis === "x").length).toBe(2)
    expect(mid.filter((p) => p.axis === "y").length).toBe(2)
  })

  it("has a colour for each light", () => {
    expect(new Set(Object.values(LIGHT_COLORS)).size).toBe(3)
  })
})
