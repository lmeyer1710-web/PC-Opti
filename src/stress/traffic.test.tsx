import { describe, expect, it } from "vitest"
import { generateCity, KIND, SIZE } from "./city"
import { Traffic } from "./traffic"

const city = generateCity(3)
const DIRS = [[1, 0], [0, 1], [-1, 0], [0, -1]]

describe("traffic", () => {
  it("starts the cars on roads, apart from each other", () => {
    const t = new Traffic(city, 40, 1)
    expect(t.cars.length).toBe(40)
    for (const c of t.cars) expect(city.at(Math.floor(c.x), Math.floor(c.y))).toBe(KIND.road)
    for (const a of t.cars) for (const b of t.cars) if (a !== b) expect(Math.hypot(a.x - b.x, a.y - b.y)).toBeGreaterThan(3)
  })

  it("keeps every car on the road for two minutes, turning at crossings and never leaving the map", () => {
    const t = new Traffic(city, 40, 2)
    const turned = new Set<number>()
    const first = new Map(t.cars.map((c) => [c.id, c.dir]))
    for (let i = 0; i < 30 * 120; i++) {
      t.step(1 / 30, [])
      for (const c of t.cars) {
        expect(city.at(Math.floor(c.x), Math.floor(c.y))).toBe(KIND.road)
        expect(c.x).toBeGreaterThan(0); expect(c.x).toBeLessThan(SIZE)
        expect(c.y).toBeGreaterThan(0); expect(c.y).toBeLessThan(SIZE)
        if (c.dir !== first.get(c.id)) turned.add(c.id)
      }
    }
    expect(turned.size).toBeGreaterThan(20)
  }, 60000)

  it("keeps cars in the same lane from driving through each other, and keeps traffic moving", () => {
    const t = new Traffic(city, 40, 5)
    let moving = 0, samples = 0, closest = Infinity
    for (let i = 0; i < 30 * 90; i++) {
      t.step(1 / 30, [])
      for (const a of t.cars) {
        moving += a.speed > 0.5 ? 1 : 0; samples++
        for (const b of t.cars) {
          if (a.id >= b.id || a.dir !== b.dir) continue
          const [vx, vy] = DIRS[a.dir]
          const lateral = Math.abs((b.x - a.x) * vy - (b.y - a.y) * vx)
          if (lateral < 0.3) closest = Math.min(closest, Math.hypot(a.x - b.x, a.y - b.y))
        }
      }
    }
    expect(closest).toBeGreaterThan(1)
    expect(moving / samples).toBeGreaterThan(0.4)
  }, 60000)

  it("stops for something parked in its way", () => {
    const t = new Traffic(city, 1, 9)
    const c = t.cars[0]
    const [vx, vy] = DIRS[c.dir]
    const block = { x: c.x + vx * 5, y: c.y + vy * 5 }
    for (let i = 0; i < 30 * 5; i++) t.step(1 / 30, [block])
    expect(Math.hypot(c.x - block.x, c.y - block.y)).toBeGreaterThan(1.5)
  })

  it("lets a car be taken out of the traffic", () => {
    const t = new Traffic(city, 5, 4)
    const c = t.cars[0]
    t.remove(c)
    expect(t.cars).not.toContain(c)
    expect(t.cars.length).toBe(4)
  })
})
