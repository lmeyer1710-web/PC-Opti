import { describe, expect, it } from "vitest"
import { BLOCKS, generateCity, KIND, PERIOD, SIZE } from "./city"

describe("city", () => {
  const city = generateCity(7)

  it("is a square with roads on a grid and a road all the way round", () => {
    expect(city.size).toBe(SIZE)
    expect(SIZE).toBe(BLOCKS * PERIOD + 4)
    for (let i = 0; i < SIZE; i++) {
      expect(city.at(i, 0)).toBe(KIND.road)
      expect(city.at(0, i)).toBe(KIND.road)
      expect(city.at(i, SIZE - 1)).toBe(KIND.road)
      expect(city.at(SIZE - 1, i)).toBe(KIND.road)
    }
    expect(city.at(PERIOD + 1, 30)).toBe(KIND.road)
    expect(city.at(4, 4)).toBe(KIND.sidewalk)
  })

  it("has the same layout for the same seed and a different one for another", () => {
    expect(Array.from(generateCity(7).height)).toEqual(Array.from(city.height))
    expect(Array.from(generateCity(8).height)).not.toEqual(Array.from(city.height))
  })

  it("puts solid buildings of a sensible height in the lots, never on roads or sidewalks", () => {
    let buildings = 0, parks = 0
    for (let y = 0; y < SIZE; y++) for (let x = 0; x < SIZE; x++) {
      const k = city.at(x, y)
      if (k === KIND.building) { buildings++; expect(city.height[y * SIZE + x]).toBeGreaterThanOrEqual(3); expect(city.solid(x, y)).toBe(true) }
      else { expect(city.height[y * SIZE + x]).toBe(0); if (k === KIND.park) parks++ }
      if (k === KIND.road || k === KIND.sidewalk) expect(city.solid(x, y)).toBe(false)
    }
    expect(buildings).toBeGreaterThan(SIZE * SIZE * 0.25)
    expect(parks).toBeGreaterThan(0)
  })

  it("treats everything outside the map as solid", () => {
    expect(city.solid(-1, 5)).toBe(true)
    expect(city.solid(5, SIZE)).toBe(true)
  })

  it("lets you walk from any road cell to any other", () => {
    const seen = new Set<number>([0])
    const stack = [0]
    while (stack.length) {
      const i = stack.pop()!, x = i % SIZE, y = Math.floor(i / SIZE)
      for (const [dx, dy] of [[1, 0], [-1, 0], [0, 1], [0, -1]]) {
        const nx = x + dx, ny = y + dy
        if (!city.solid(nx, ny) && !seen.has(ny * SIZE + nx)) { seen.add(ny * SIZE + nx); stack.push(ny * SIZE + nx) }
      }
    }
    for (let y = 0; y < SIZE; y++) for (let x = 0; x < SIZE; x++) if (city.at(x, y) === KIND.road) expect(seen.has(y * SIZE + x)).toBe(true)
  })
})
