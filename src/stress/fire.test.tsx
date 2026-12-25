import { describe, expect, it } from "vitest"
import { PointLight } from "three"
import { buildTower } from "./structure"
import { buildWarehouse } from "./buildings"
import { Fires, MAX_BURNING } from "./fire"
import { Rubble } from "./rubble"
import { LocalWorld } from "./physics-host"

const fx = { flames() {}, embers() {}, smokePlume() {} }
const seeded = (s = 7) => () => { s = (s * 1664525 + 1013904223) >>> 0; return s / 4294967296 }

describe("fire", () => {
  it("catches only timber, spreads along joints to more timber, and stops at the cap", () => {
    const s = buildWarehouse({ x: 0, z: 0 }, 1)
    const r = new LocalWorld([s])
    const lights = [new PointLight(), new PointLight()]
    const fires = new Fires(() => r, fx as never, seeded(), lights)
    const roof = s.pieces.filter((p) => p.material === "wood")
    const top = Math.max(...roof.map((p) => p.y))
    fires.ignite({ x: 0, y: top, z: 0 }, 3)
    const lit = fires.burning.size
    expect(lit).toBeGreaterThan(0)
    expect([...fires.burning.keys()].every((id) => s.pieces.find((p) => p.id === id)!.material === "wood")).toBe(true)
    for (let i = 0; i < 20 * 10; i++) fires.step(0.1, () => {})
    expect(fires.burning.size).toBeGreaterThan(lit)
    expect(fires.burning.size).toBeLessThanOrEqual(MAX_BURNING)
    expect(lights.some((l) => l.intensity > 0)).toBe(true)
    fires.clear()
    expect(lights.every((l) => l.intensity === 0)).toBe(true)
  })

  it("weakens joints until they give way", () => {
    const s = buildTower({ x: 0, z: 0 }, 1)
    const r = new Rubble([s])
    const before = r.stats()
    const all = s.pieces.map((p) => p.id)
    for (let i = 0; i < 60; i++) r.weaken(all, 5)
    expect(r.stats().joints).toBeLessThan(before.joints)
  })
})
