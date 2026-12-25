import { describe, expect, it } from "vitest"
import { buildChurch } from "./buildings"
import { Rubble } from "./rubble"
import { overturning } from "./support"

const church = () => buildChurch({ x: 0, z: 0 }, 1)
const without = (s: ReturnType<typeof church>, gone: (p: (typeof s.pieces)[number]) => boolean) => {
  const pieces = s.pieces.filter((p) => !gone(p))
  const ids = new Set(pieces.map((p) => p.id))
  return { pieces, joints: s.joints.filter((j) => ids.has(j.a) && ids.has(j.b)) }
}

describe("toppling", () => {
  it("leaves a whole bell tower, or one missing a single block at its foot, standing", () => {
    const s = church()
    expect(overturning(s.pieces, s.joints).every((o) => o.ratio === 0)).toBe(true)
    const one = s.pieces.find((p) => p.part === "tower" && p.y < 0.5 && p.z < -12)!
    const w = without(s, (p) => p.id === one.id)
    expect(Math.max(...overturning(w.pieces, w.joints).map((o) => o.ratio))).toBeLessThan(1)
  })

  it("tips the tower forward into the street when its front and sides are blown at the foot, though its back wall still stands against the church", () => {
    const s = church()
    const r = new Rubble([s], { stone: 240 })
    const spire = s.pieces.filter((p) => p.part === "tower" && p.kind === "board").map((p) => p.id)
    const top = Math.max(...spire.map((id) => r.transform(id).y))
    const cols = s.pieces.filter((p) => p.bearing && p.y - p.sy / 2 < 0.05 && p.z < -10.2).sort((a, b) => a.x - b.x || a.z - b.z).slice(0, 7)
    for (const p of cols) { r.detonate({ x: p.x, y: p.y, z: p.z - (p.sz / 2 + 0.3) }); for (let i = 0; i < 12; i++) r.step(1 / 60) }
    for (let i = 0; i < 7 * 60; i++) r.step(1 / 60)
    const now = spire.filter((id) => r.pieces.has(id)).map((id) => r.transform(id))
    expect(Math.max(...now.map((t) => t.y))).toBeLessThan(top / 3)
    // Forward is -z: the spire lands well out in front of where the tower stood.
    expect(now.reduce((a, t) => a + t.z, 0) / now.length).toBeLessThan(-20)
  }, 240000)
})
