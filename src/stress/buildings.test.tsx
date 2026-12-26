import { describe, expect, it } from "vitest"
import { buildChurch, buildGarage, buildGlassTower, buildHotel, buildWarehouse } from "./buildings"
import { components, materialOf, type Structure } from "./structure"

const all = [["hotel", buildHotel], ["office tower", buildGlassTower], ["car park", buildGarage], ["warehouse", buildWarehouse], ["church", buildChurch]] as const

const overlaps = (s: Structure) => {
  // Pieces sorted by x, so only near neighbours are compared.
  const ps = [...s.pieces].sort((a, b) => a.x - a.sx / 2 - (b.x - b.sx / 2))
  let n = 0
  for (let i = 0; i < ps.length; i++) for (let j = i + 1; j < ps.length && ps[j].x - ps[j].sx / 2 < ps[i].x + ps[i].sx / 2; j++) {
    const a = ps[i], b = ps[j]
    const ox = Math.min(a.x + a.sx / 2, b.x + b.sx / 2) - Math.max(a.x - a.sx / 2, b.x - b.sx / 2)
    const oy = Math.min(a.y + a.sy / 2, b.y + b.sy / 2) - Math.max(a.y - a.sy / 2, b.y - b.sy / 2)
    const oz = Math.min(a.z + a.sz / 2, b.z + b.sz / 2) - Math.max(a.z - a.sz / 2, b.z - b.sz / 2)
    if (ox > 0.02 && oy > 0.02 && oz > 0.02) n++
  }
  return n
}

describe("the big buildings", () => {
  it("stand on the ground, hold together as one piece, and have no two pieces in the same space", () => {
    for (const [name, build] of all) for (const detail of [1, 4]) {
      const s = build({ x: 0, z: 0 }, detail)
      expect(Math.min(...s.pieces.map((p) => p.y - p.sy / 2)), name).toBeCloseTo(0, 5)
      expect(components(s.pieces.map((p) => p.id), s.joints).length, name).toBe(1)
      expect(overlaps(s), name).toBe(0)
    }
  })

  it("are each built from several materials, with load-bearing columns or walls at ground level", () => {
    for (const [name, build] of all) {
      const s = build({ x: 0, z: 0 }, 1)
      const mats = new Set(s.pieces.map(materialOf))
      expect(mats.size, name).toBeGreaterThanOrEqual(name === "car park" ? 2 : 3)
      expect(s.pieces.some((p) => p.bearing && p.y - p.sy / 2 < 0.01), name).toBe(true)
    }
  })

  it("are big: hundreds of pieces each, and more at a higher detail level", () => {
    for (const [name, build] of all) {
      const lo = build({ x: 0, z: 0 }, 1).pieces.length, hi = build({ x: 0, z: 0 }, 5).pieces.length
      expect(lo, name).toBeGreaterThan(300)
      expect(hi, name).toBeGreaterThanOrEqual(lo)
    }
  })

  it("join glass to its frame far more weakly than steel to steel", () => {
    const s = buildGlassTower({ x: 0, z: 0 }, 1)
    const by = new Map(s.pieces.map((p) => [p.id, p]))
    const kind = (a: string, b: string) => s.joints.filter((j) => { const m = [materialOf(by.get(j.a)!), materialOf(by.get(j.b)!)].sort().join(); return m === [a, b].sort().join() })
    const avg = (js: typeof s.joints) => js.reduce((t, j) => t + j.strength, 0) / js.length
    expect(avg(kind("glass", "steel"))).toBeLessThan(avg(kind("steel", "steel")) / 10)
  })
})
