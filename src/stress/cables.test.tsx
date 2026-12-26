import { describe, expect, it } from "vitest"
import { Scene } from "three"
import { buildPole } from "./buildings"
import { Cables } from "./cables"
import { Fx } from "./fx"
import { layout } from "./layout"
import { LocalWorld } from "./physics-host"
import { components } from "./structure"
import { weigh } from "./support"

const seeded = (s = 9) => () => { s = (s * 1664525 + 1013904223) >>> 0; return s / 4294967296 }

describe("power lines and conduit", () => {
  it("puts up poles that stand on their own, one with a transformer", () => {
    const p = buildPole({ x: 0, z: 0 }, 1, 70000, true)
    expect(components(p.pieces.map((q) => q.id), p.joints).length).toBe(1)
    const w = weigh(p.pieces, p.joints)
    expect(w.unsupported.size).toBe(0)
    expect(Math.max(...w.strains.map((s) => s.ratio))).toBeLessThan(0.95)
    expect(p.pieces.some((q) => q.material === "steel")).toBe(true)
  })

  it("strings wires between the poles, drops to the buildings and conduit along the floors, all intact at first", () => {
    const structures = layout(1)
    const flashes: number[] = []
    const cables = new Cables(new Scene(), new Fx(new Scene(), seeded(), false), (_at, c) => flashes.push(c), seeded())
    cables.build(structures)
    expect(cables.count).toBeGreaterThan(30)
    const world = new LocalWorld(structures)
    for (let i = 0; i < 30; i++) { world.step(1 / 60); cables.step(1 / 60, world) }
    expect(cables.brokenCount).toBe(0)
  })

  it("rips a cable with a flash when a pole it hangs from is blown down", () => {
    const structures = layout(1)
    const cables = new Cables(new Scene(), new Fx(new Scene(), seeded(), false), () => {}, seeded())
    cables.build(structures)
    const world = new LocalWorld(structures)
    const pole = structures.filter((s) => s.name === "pole")[0]
    const foot = pole.pieces.find((p) => p.kind === "post" && p.y < 2)!
    for (let k = 0; k < 3; k++) world.detonate({ x: foot.x + 0.4, y: foot.y, z: foot.z }, 1)
    for (let i = 0; i < 240; i++) { world.step(1 / 60); cables.step(1 / 60, world) }
    expect(cables.brokenCount).toBeGreaterThan(0)
    expect(cables.ripped).toBe(cables.brokenCount)
  }, 120000)
})
