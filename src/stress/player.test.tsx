import { describe, expect, it } from "vitest"
import { generateCity, KIND, SIZE } from "./city"
import { Traffic } from "./traffic"
import { World } from "./player"

const city = generateCity(11)
const roadCell = () => { for (let y = 2; y < SIZE; y++) for (let x = 2; x < SIZE; x++) if (city.at(x, y) === KIND.road && city.at(x + 1, y) === KIND.road) return { x: x + 0.5, y: y + 0.5 }; throw new Error("no road") }

function world() {
  const traffic = new Traffic(city, 0, 1)
  const w = new World(city, traffic)
  return { w, traffic }
}

describe("on foot", () => {
  it("walks at a steady pace and never into a building", () => {
    const { w } = world()
    const p = roadCell()
    w.player.x = p.x; w.player.y = p.y
    w.walk(1, 1, 0)
    expect(w.player.x - p.x).toBeGreaterThan(2)
    // Aim at the nearest building and walk for a long time.
    let bx = 0, by = 0, best = Infinity
    for (let y = 0; y < SIZE; y++) for (let x = 0; x < SIZE; x++) if (city.at(x, y) === KIND.building) { const d = Math.hypot(x - p.x, y - p.y); if (d < best) { best = d; bx = x; by = y } }
    const dx = bx + 0.5 - w.player.x, dy = by + 0.5 - w.player.y, n = Math.hypot(dx, dy)
    for (let i = 0; i < 300; i++) { w.walk(1 / 30, dx / n, dy / n); expect(city.solid(Math.floor(w.player.x), Math.floor(w.player.y))).toBe(false) }
  })
})

describe("getting in and out of cars", () => {
  it("can't get in a car that is far away, and can get in one that is close", () => {
    const { w, traffic } = world()
    const p = roadCell()
    traffic.cars.push({ id: 1, x: p.x + 10, y: p.y, dir: 0, speed: 0, color: 0xff0000, stuck: 0, ghost: 0 })
    w.player.x = p.x; w.player.y = p.y
    expect(w.toggleCar()).toBe(false)
    expect(w.mode).toBe("walk")
    w.player.x = p.x + 9; w.player.y = p.y
    expect(w.toggleCar()).toBe(true)
    expect(w.mode).toBe("drive")
    expect(traffic.cars.length).toBe(0)
  })

  it("drives, stops against a building, and leaves the car parked where the player can walk", () => {
    const { w, traffic } = world()
    const p = roadCell()
    traffic.cars.push({ id: 1, x: p.x, y: p.y, dir: 0, speed: 0, color: 0xff0000, stuck: 0, ghost: 0 })
    w.player.x = p.x; w.player.y = p.y
    w.toggleCar()
    for (let i = 0; i < 30 * 4; i++) w.drive(1 / 30, 1, 0)
    expect(w.car!.speed).toBeGreaterThan(5)
    // Keep going straight until something solid is in the way: the car must never end up inside it.
    for (let i = 0; i < 30 * 30; i++) { w.drive(1 / 30, 1, 0); expect(city.solid(Math.floor(w.car!.x), Math.floor(w.car!.y))).toBe(false) }
    w.car!.speed = 0
    expect(w.toggleCar()).toBe(true)
    expect(w.mode).toBe("walk")
    expect(city.solid(Math.floor(w.player.x), Math.floor(w.player.y))).toBe(false)
    expect(w.parked.length).toBe(1)
  })

  it("won't let the player step out of a fast car", () => {
    const { w, traffic } = world()
    const p = roadCell()
    traffic.cars.push({ id: 1, x: p.x, y: p.y, dir: 0, speed: 0, color: 1, stuck: 0, ghost: 0 })
    w.player.x = p.x; w.player.y = p.y
    w.toggleCar()
    w.car!.speed = 8
    expect(w.toggleCar()).toBe(false)
    expect(w.mode).toBe("drive")
  })
})
