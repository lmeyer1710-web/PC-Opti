import { describe, expect, it } from "vitest"
import { blast, buildCrane, buildTank, buildTower, buildBridge, buildHouse, components, standing, type Structure } from "./structure"

const bounds = (s: Structure) => {
  let minY = Infinity, maxY = -Infinity
  for (const p of s.pieces) { minY = Math.min(minY, p.y - p.sy / 2); maxY = Math.max(maxY, p.y + p.sy / 2) }
  return { minY, maxY }
}

describe("buildings made of planks and beams", () => {
  const all = [["tower", buildTower], ["house", buildHouse], ["bridge", buildBridge], ["crane", buildCrane], ["tank", buildTank]] as const

  it("rest on the ground, and each is one connected piece to begin with", () => {
    for (const [name, build] of all) {
      const s = build({ x: 0, z: 0 }, 1)
      expect(bounds(s).minY, name).toBeCloseTo(0, 5)
      const parts = components(s.pieces.map((p) => p.id), s.joints)
      expect(parts.length, name).toBe(1)
    }
  })

  it("never has two pieces occupying the same space", () => {
    for (const [name, build] of all) {
      const s = build({ x: 0, z: 0 }, 1)
      for (let i = 0; i < s.pieces.length; i++) for (let j = i + 1; j < s.pieces.length; j++) {
        const a = s.pieces[i], b = s.pieces[j]
        const ox = Math.min(a.x + a.sx / 2, b.x + b.sx / 2) - Math.max(a.x - a.sx / 2, b.x - b.sx / 2)
        const oy = Math.min(a.y + a.sy / 2, b.y + b.sy / 2) - Math.max(a.y - a.sy / 2, b.y - b.sy / 2)
        const oz = Math.min(a.z + a.sz / 2, b.z + b.sz / 2) - Math.max(a.z - a.sz / 2, b.z - b.sz / 2)
        expect(ox > 0.02 && oy > 0.02 && oz > 0.02, `${name} ${a.id}/${b.id}`).toBe(false)
      }
    }
  })

  it("has more, smaller planks at a higher detail level, with the same total weight", () => {
    const a = buildTower({ x: 0, z: 0 }, 1), b = buildTower({ x: 0, z: 0 }, 3)
    expect(b.pieces.length).toBeGreaterThan(a.pieces.length * 1.8)
    const mass = (s: Structure) => s.pieces.reduce((t, p) => t + p.mass, 0)
    expect(mass(b)).toBeCloseTo(mass(a), 3)
  })

  it("is placed where you ask", () => {
    const s = buildTower({ x: 20, z: -10 }, 1)
    const cx = s.pieces.reduce((t, p) => t + p.x, 0) / s.pieces.length, cz = s.pieces.reduce((t, p) => t + p.z, 0) / s.pieces.length
    expect(cx).toBeCloseTo(20, 0); expect(cz).toBeCloseTo(-10, 0)
  })
})

describe("the crane", () => {
  it("balances over the middle of its base, so it only falls when the base is damaged", () => {
    const s = buildCrane({ x: 5, z: 3 }, 1)
    const m = s.pieces.reduce((t, p) => t + p.mass, 0)
    expect(s.pieces.reduce((t, p) => t + p.mass * p.x, 0) / m).toBeCloseTo(5, 0)
    expect(s.pieces.reduce((t, p) => t + p.mass * p.z, 0) / m).toBeCloseTo(3, 0)
  })
})

describe("blasts", () => {
  it("destroy the planks right next to the charge and weaken joints a little further out, but leave far-off parts alone", () => {
    const s = buildTower({ x: 0, z: 0 }, 1)
    const target = s.pieces.find((p) => p.kind === "post")!
    const r = blast(s, { x: target.x, y: target.y, z: target.z }, 1)
    expect(r.destroyed).toContain(target.id)
    expect(r.destroyed.length).toBeLessThan(s.pieces.length / 3)
    const far = s.pieces.reduce((best, p) => (p.y > best.y ? p : best), s.pieces[0])
    expect(r.destroyed).not.toContain(far.id)
  })

  it("add up: a joint that survives one charge can fail under the next one", () => {
    const s = buildTower({ x: 0, z: 0 }, 1)
    const p = s.pieces.find((q) => q.kind === "post")!
    const at = { x: p.x + 2.6, y: p.y, z: p.z }
    const first = blast(s, at, 1), second = blast(s, at, 1), third = blast(s, at, 1)
    expect(first.brokenJoints + second.brokenJoints + third.brokenJoints).toBeGreaterThan(first.brokenJoints)
  })

  it("throws pieces away from the charge, harder when they are close", () => {
    const s = buildTower({ x: 0, z: 0 }, 1)
    const p = s.pieces.find((q) => q.kind === "post")!
    const r = blast(s, { x: p.x - 0.6, y: p.y, z: p.z }, 1)
    const hit = r.impulses.get(p.id)!
    expect(hit.x).toBeGreaterThan(0)
    expect(Math.hypot(hit.x, hit.y, hit.z)).toBeGreaterThan(2)
  })
})

describe("the house roof", () => {
  it("rises to a ridge above the top floor, narrowing as it goes", () => {
    const s = buildHouse({ x: 0, z: 0 }, 1)
    const floorTop = 2 * (2.8 + 0.35)
    expect(bounds(s).maxY).toBeGreaterThan(floorTop + 0.9)
    const roof = s.pieces.filter((p) => p.y - p.sy / 2 >= floorTop - 0.01)
    expect(roof.length).toBeGreaterThanOrEqual(3)
    const width = (y: number) => Math.max(...roof.filter((p) => Math.abs(p.y - y) < 0.01).map((p) => p.sz))
    const rows = [...new Set(roof.map((p) => Math.round(p.y * 100) / 100))].sort((a, b) => a - b)
    expect(width(rows[rows.length - 1])).toBeLessThan(width(rows[0]))
  })
})

describe("standing", () => {
  const tower = () => buildTower({ x: 0, z: 0 }, 1)
  const tops = (s: Structure) => new Map(s.pieces.map((p) => [p.id, p.y + p.sy / 2]))

  it("counts a building that has not moved as standing", () => {
    const s = tower(), t = tops(s)
    expect(standing(s, (id) => t.get(id) ?? null)).toBe(true)
  })

  it("counts a building as down once nothing is left above about half its height", () => {
    const s = tower(), t = tops(s)
    const top = Math.max(...t.values())
    expect(standing(s, (id) => Math.min(t.get(id)!, top * 0.4))).toBe(false)
  })

  it("ignores pieces that were removed, and is down when none remain", () => {
    const s = tower(), t = tops(s)
    expect(standing(s, () => null)).toBe(false)
    const top = Math.max(...t.values())
    // Only the lowest pieces are left.
    expect(standing(s, (id) => (t.get(id)! < top * 0.3 ? t.get(id)! : null))).toBe(false)
  })

  it("stays standing after losing a few low pieces if the top is still up", () => {
    const s = tower(), t = tops(s)
    const low = s.pieces.filter((p) => p.y < 1).slice(0, 2).map((p) => p.id)
    expect(standing(s, (id) => (low.includes(id) ? null : t.get(id)!))).toBe(true)
  })
})
