import { describe, expect, it } from "vitest"
import { buildGarage, buildHotel } from "./buildings"
import { MAX_GENERATIONS, Rubble } from "./rubble"
import { materialOf } from "./structure"

describe("pieces breaking up", () => {
  it("a slab broken in place becomes smaller pieces with the same total weight, joined to each other and to its neighbours", () => {
    const s = buildGarage({ x: 0, z: 0 }, 1)
    const r = new Rubble([s], { concrete: 100 })
    const slab = s.pieces.find((p) => p.material === "concrete" && p.kind === "board" && p.y > 5)!
    const before = r.joints.length
    const kids = r.split(slab.id, false)
    expect(kids.length).toBe(4)
    expect(r.pieces.has(slab.id)).toBe(false)
    const mass = kids.reduce((t, id) => t + r.pieces.get(id)!.mass, 0)
    expect(mass).toBeCloseTo(slab.mass, 6)
    // Four joints between the new pieces, and the old piece's joints kept.
    expect(r.joints.length).toBe(before + 4)
    expect(r.stats().bodies).toBe(1)
    expect(r.events.some((e) => e.kind === "split" && e.parent === slab.id && e.children?.length === 4)).toBe(true)
  })

  it("only adds as many pieces as there is room for, and stops after a couple of generations", () => {
    const s = buildGarage({ x: 0, z: 0 }, 1)
    const r = new Rubble([s], { concrete: 6 })
    const slab = s.pieces.find((p) => p.material === "concrete" && p.kind === "board" && p.y > 5)!
    const kids = r.split(slab.id, true)
    expect(kids.length).toBe(4)
    expect(r.split(kids[0], true)).toEqual([])
    const r2 = new Rubble([buildGarage({ x: 0, z: 0 }, 1)], { concrete: 1000 })
    let ids = [r2.pieces.values().next().value!.id]
    for (let g = 0; g < MAX_GENERATIONS + 1; g++) ids = ids.flatMap((id) => r2.split(id, true)).slice(0, 1)
    expect(ids).toEqual([])
  })

  it("happens in a real collapse: the hotel's masonry and floors break up as they land", () => {
    const s = buildHotel({ x: 0, z: 0 }, 1)
    const r = new Rubble([s], { concrete: 600, brick: 600, stone: 100 })
    r.remove(s.pieces.filter((p) => p.bearing && p.y < 4 && p.z > 4).map((p) => p.id))
    let splits = 0
    for (let i = 0; i < 10 * 60; i++) { r.step(1 / 60); splits += r.events.filter((e) => e.kind === "split").length; r.events.length = 0 }
    expect(splits).toBeGreaterThan(3)
    for (const p of r.pieces.values()) expect(Number.isFinite(r.transform(p.id).y)).toBe(true)
    expect([...r.pieces.values()].every((p) => materialOf(p))).toBe(true)
  }, 180000)
})
