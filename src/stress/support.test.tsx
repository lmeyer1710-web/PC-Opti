import { describe, expect, it } from "vitest"
import { buildBridge, buildCrane, buildFence, buildHouse, buildScaffold, buildTank, buildTower, buildWall, type Structure } from "./structure"
import { buildChurch, buildGarage, buildGlassTower, buildHotel, buildWarehouse } from "./buildings"
import { Rubble } from "./rubble"
import { weigh } from "./support"

const without = (s: Structure, gone: Set<number>) => weigh(s.pieces.filter((p) => !gone.has(p.id)), s.joints.filter((j) => !gone.has(j.a) && !gone.has(j.b)))
const worst = (w: ReturnType<typeof weigh>) => Math.max(0, ...w.strains.map((s) => s.ratio))

describe("load paths", () => {
  it("leave every building standing as built: no joint overloaded, nothing reaching out further than it can", () => {
    const builds = [buildHotel, buildGlassTower, buildGarage, buildWarehouse, buildChurch, buildTower, buildHouse, buildBridge, buildTank, buildScaffold, buildWall, buildFence]
    for (const b of builds) for (const detail of [1, 3, 5]) {
      const s = b({ x: 0, z: 0 }, detail)
      const w = weigh(s.pieces, s.joints)
      expect(worst(w), `${s.name} at detail ${detail}`).toBeLessThan(0.95)
      expect(w.unsupported.size, `${s.name} at detail ${detail}`).toBe(0)
    }
  })

  it("send the weight of a floor down its columns: a slab standing on a column has nothing to reach", () => {
    const s = buildGarage({ x: 0, z: 0 }, 1)
    const w = weigh(s.pieces, s.joints)
    const onColumn = s.pieces.find((p) => p.material === "concrete" && p.kind === "board" && Math.abs(p.x + 7) < 0.1 && Math.abs(p.z + 5) < 0.1 && p.y < 3)!
    expect(w.reach.get(onColumn.id)).toBe(0)
  })

  it("overload the floors over a row of columns that has been taken away", () => {
    const h = buildHotel({ x: 0, z: 0 }, 1)
    const front = new Set(h.pieces.filter((p) => p.bearing && p.y < 4 && p.z > 4).map((p) => p.id))
    const w = without(h, front)
    expect(worst(w)).toBeGreaterThan(1.5)
    const g = buildGarage({ x: 0, z: 0 }, 1)
    expect(worst(without(g, new Set(g.pieces.filter((p) => p.bearing && p.y < 2 && p.z > 5).map((p) => p.id))))).toBeGreaterThan(1)
  })

  it("let glass carry nothing: a building's weight never goes through a window", () => {
    const h = buildHotel({ x: 0, z: 0 }, 1)
    const w = weigh(h.pieces, h.joints)
    const glass = new Set(h.pieces.filter((p) => p.material === "glass").map((p) => p.id))
    for (const s of w.strains) expect(glass.has(s.joint.a) || glass.has(s.joint.b)).toBe(false)
  })
})

describe("a building that loses its columns", () => {
  const run = (r: Rubble, seconds: number) => { for (let i = 0; i < seconds * 60; i++) r.step(1 / 60) }

  it("stays up when nothing is touched", () => {
    const s = buildHotel({ x: 0, z: 0 }, 1)
    const r = new Rubble([s])
    run(r, 4)
    expect(r.stats().bodies).toBe(1)
    expect(r.overloads).toBe(0)
  }, 120000)

  it("comes down over the missing columns, and the rest of it stays standing", () => {
    const s = buildHotel({ x: 0, z: 0 }, 1)
    const r = new Rubble([s])
    run(r, 0.5)
    r.remove(s.pieces.filter((p) => p.bearing && p.y < 4 && p.z > 4).map((p) => p.id))
    run(r, 10)
    const drop = (test: (p: (typeof s.pieces)[number]) => boolean) => {
      const ps = s.pieces.filter((p) => test(p) && r.pieces.has(p.id))
      return ps.reduce((t, p) => t + (p.y - r.transform(p.id).y), 0) / Math.max(1, ps.length)
    }
    expect(drop((p) => p.z > 3 && p.y > 12)).toBeGreaterThan(6)
    expect(Math.abs(drop((p) => p.z < -3 && p.y > 12))).toBeLessThan(0.2)
  }, 180000)

  it("throws up dust where masonry breaks and shatters its windows", () => {
    const s = buildHotel({ x: 0, z: 0 }, 1)
    const r = new Rubble([s])
    r.remove(s.pieces.filter((p) => p.bearing && p.y < 4 && p.z > 4).map((p) => p.id))
    const kinds = new Set<string>()
    for (let i = 0; i < 8 * 60; i++) { r.step(1 / 60); for (const e of r.events) kinds.add(`${e.kind}:${e.material}`); r.events.length = 0 }
    expect(kinds.has("break:brick") || kinds.has("break:concrete")).toBe(true)
    expect(kinds.has("shatter:glass")).toBe(true)
  }, 180000)
})

describe("materials under a charge", () => {
  it("glass near a charge shatters and is gone; steel a little further off is still there", () => {
    const s = buildGlassTower({ x: 0, z: 0 }, 1)
    const r = new Rubble([s])
    const pane = s.pieces.find((p) => p.material === "glass" && p.y < 3 && p.z < -5)!
    const beam = s.pieces.find((p) => p.material === "steel" && p.kind === "beam" && p.y < 4 && p.z < -5)!
    r.detonate({ x: pane.x, y: pane.y, z: pane.z - 1.2 }, 1)
    expect(r.pieces.has(pane.id)).toBe(false)
    expect(r.pieces.has(beam.id)).toBe(true)
    expect(r.events.some((e) => e.kind === "shatter")).toBe(true)
  })
  it("a crane still balances: the old timber buildings keep their behaviour", () => {
    const s = buildCrane({ x: 0, z: 0 }, 1)
    expect(weigh(s.pieces, s.joints).unsupported.size).toBe(0)
  })
})
