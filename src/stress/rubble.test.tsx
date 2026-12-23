import { describe, expect, it } from "vitest"
import { Rubble } from "./rubble"
import { buildCrane, buildTower, type Piece, type Structure } from "./structure"

const run = (r: Rubble, seconds: number) => { for (let i = 0; i < seconds * 60; i++) r.step(1 / 60) }
const topPiece = (s: Structure) => s.pieces.reduce((best, p) => (p.y > best.y ? p : best), s.pieces[0])
const where = (r: Rubble, p: Piece) => r.transform(p.id)
/** The pieces standing on the ground (bottom within 5 cm of it) on one side of the middle, taking in a bit more than half (so it is not balanced on a knife edge). */
const baseSide = (s: Structure, cx: number, side: "+x" | "-x" | "+z" | "-z") =>
  s.pieces.filter((p) => p.y - p.sy / 2 < 0.05 && (side === "+x" ? p.x > cx - 0.5 : side === "-x" ? p.x < cx + 0.5 : side === "+z" ? p.z > cx - 0.5 : p.z < cx + 0.5))

describe("a standing building", () => {
  it("stays put: a tower left alone for ten seconds doesn't creep, sag or topple", () => {
    const s = buildTower({ x: 0, z: 0 }, 1)
    const r = new Rubble([s])
    const top = topPiece(s)
    run(r, 10)
    const t = where(r, top)
    expect(Math.abs(t.x - top.x)).toBeLessThan(0.05)
    expect(Math.abs(t.z - top.z)).toBeLessThan(0.05)
    expect(Math.abs(t.y - top.y)).toBeLessThan(0.05)
  })
})

describe("taking away half of the base", () => {
  const topple = (build: typeof buildTower, side: "+x" | "-x" | "+z" | "-z") => {
    const s = build({ x: 0, z: 0 }, 1)
    const r = new Rubble([s])
    const top = topPiece(s)
    const ids = baseSide(s, 0, side).map((p) => p.id)
    r.remove(ids)
    run(r, 12)
    const t = where(r, top)
    return { dx: t.x - top.x, dy: t.y - top.y, dz: t.z - top.z, startY: top.y, r, total: s.pieces.length }
  }

  it("makes a tower lean and fall towards the side that was taken away", () => {
    const east = topple(buildTower, "+x")
    expect(east.dx).toBeGreaterThan(3)
    expect(east.dy).toBeLessThan(-east.startY * 0.4)
    expect(Math.abs(east.dz)).toBeLessThan(east.dx * 0.6)
    const west = topple(buildTower, "-x")
    expect(west.dx).toBeLessThan(-3)
    const south = topple(buildTower, "+z")
    expect(south.dz).toBeGreaterThan(3)
    expect(Math.abs(south.dx)).toBeLessThan(south.dz * 0.6)
  }, 120000)

  it("does the same to a crane: it leans and falls towards the missing half of its base", () => {
    const east = topple(buildCrane, "+x")
    expect(east.dx).toBeGreaterThan(3)
    expect(east.dy).toBeLessThan(-east.startY * 0.25)
    const west = topple(buildCrane, "-x")
    expect(west.dx).toBeLessThan(-3)
    expect(west.dy).toBeLessThan(-west.startY * 0.25)
  }, 120000)

  it("breaks apart when it hits the ground, instead of lying there in one piece", () => {
    const e = topple(buildTower, "+x")
    const st = e.r.stats()
    expect(st.bodies).toBeGreaterThan(3)
    expect(st.largest).toBeLessThan(e.total * 0.9)
  }, 120000)
})

describe("charges", () => {
  it("blowing every support on one side of a tower brings it down that way", () => {
    const s = buildTower({ x: 0, z: 0 }, 1)
    const r = new Rubble([s])
    const top = topPiece(s)
    // One charge at each piece standing on the east side of the base, set off one after another.
    const base = baseSide(s, 0, "+x")
    for (const p of base) { r.detonate({ x: p.x, y: p.y, z: p.z }, 1); run(r, 0.1) }
    run(r, 25)
    const t = where(r, top)
    expect(t.x - top.x).toBeGreaterThan(2.5)
    expect(top.y - t.y).toBeGreaterThan(8)
  }, 120000)

  it("charges that only reach the upper storeys do not bring the whole tower down", () => {
    const s = buildTower({ x: 0, z: 0 }, 1)
    const r = new Rubble([s])
    const base = s.pieces.filter((p) => p.y < 1)
    r.detonate({ x: 1.9, y: 14, z: 0 }, 1)
    run(r, 6)
    for (const p of base) expect(Math.abs(where(r, p).y - p.y)).toBeLessThan(0.1)
  }, 120000)

  it("a charge a long way from a building leaves it alone", () => {
    const s = buildTower({ x: 0, z: 0 }, 1)
    const r = new Rubble([s])
    const top = topPiece(s)
    r.detonate({ x: 30, y: 0.5, z: 0 }, 1)
    run(r, 5)
    expect(Math.abs(where(r, top).x - top.x)).toBeLessThan(0.05)
    expect(r.stats().bodies).toBe(1)
  })
})
