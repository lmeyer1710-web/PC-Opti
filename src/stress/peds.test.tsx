import { describe, expect, it } from "vitest"
import { generateCity, KIND } from "./city"
import { Pedestrians } from "./peds"

const city = generateCity(5)

describe("pedestrians", () => {
  it("start on sidewalks and stay on them for two minutes", () => {
    const p = new Pedestrians(city, 80, 1)
    expect(p.people.length).toBe(80)
    for (let i = 0; i < 30 * 120; i++) {
      p.step(1 / 30)
      for (const a of p.people) expect(city.at(Math.floor(a.x), Math.floor(a.y))).toBe(KIND.sidewalk)
    }
  })

  it("walk at a believable pace and go the way they face", () => {
    const p = new Pedestrians(city, 10, 2)
    const a = p.people[0]
    const x0 = a.x, y0 = a.y
    p.step(1)
    expect(Math.hypot(a.x - x0, a.y - y0)).toBeGreaterThan(0.5)
    expect(Math.hypot(a.x - x0, a.y - y0)).toBeLessThan(2.5)
    expect(Math.abs(Math.atan2(a.y - y0, a.x - x0) - a.angle)).toBeLessThan(0.1)
  })

  it("don't all look alike or walk in step", () => {
    const p = new Pedestrians(city, 30, 3)
    expect(new Set(p.people.map((a) => a.tone)).size).toBeGreaterThan(2)
    expect(new Set(p.people.map((a) => a.speed.toFixed(2))).size).toBeGreaterThan(5)
  })
})
