import { describe, expect, it } from "vitest"
import { Scene, type BufferAttribute, type InstancedMesh, type Points } from "three"
import { CAPACITY, Fx, throwScale } from "./fx"

const seeded = (s = 3) => () => { s = (s * 1664525 + 1013904223) >>> 0; return s / 4294967296 }
const at = { x: 0, y: 5, z: 0 }

describe("debris and dust", () => {
  it("throws more at a higher debris cap, up to six times as much, and nothing with debris off", () => {
    expect(throwScale(0)).toBe(0)
    expect(throwScale(300)).toBe(1)
    expect(throwScale(1000)).toBeGreaterThan(2)
    expect(throwScale(100000)).toBe(6)
  })

  it("counts what's in the air, lets it die by age, and clears", () => {
    const scene = new Scene()
    const fx = new Fx(scene, seeded(), false)
    fx.setCap(300, 720)
    fx.dustCloud(at, 20, 2, "brick")
    fx.sparkBurst(at, 10)
    fx.chunkBurst(at, 8, "concrete", 0.4)
    fx.step(0.016)
    expect(fx.count()).toBe(38)
    for (let i = 0; i < 40; i++) fx.step(0.5)
    expect(fx.count()).toBe(0)
    fx.dustCloud(at, 5, 2, "stone")
    fx.clear()
    expect(fx.count()).toBe(0)
  })

  it("makes its buffers once and sends only what was just thrown", () => {
    const scene = new Scene()
    const fx = new Fx(scene, seeded(), false)
    fx.setCap(2500, 720)
    const dust = scene.children.find((o) => (o as Points).isPoints) as Points
    const chunks = scene.children.find((o) => (o as InstancedMesh).isInstancedMesh) as InstancedMesh
    const pos = dust.geometry.getAttribute("position") as BufferAttribute
    const arr = pos.array
    expect(pos.count).toBe(CAPACITY.dust)
    fx.dustCloud(at, 10, 2, "brick")
    fx.step(0.016)
    expect(pos.array).toBe(arr)
    // One stretch of 10 × throwScale dust particles, three floats each.
    expect(pos.updateRanges).toEqual([{ start: 0, count: Math.round(10 * throwScale(2500)) * 3 }])
    expect(chunks.count).toBe(0)
    fx.chunkBurst(at, 4, "brick", 0.4)
    fx.step(0.016)
    expect(chunks.count).toBe(Math.round(4 * throwScale(2500)))
  })

  it("goes round its room when full, sending the two ends", () => {
    const scene = new Scene()
    const fx = new Fx(scene, seeded(), false)
    fx.setCap(300, 720)
    const dust = scene.children.find((o) => (o as Points).isPoints) as Points
    const pos = dust.geometry.getAttribute("position") as BufferAttribute
    // The dust limit at cap 300 is 2400: fill 2390, then throw 20 more.
    fx.dustCloud(at, 2390, 2, "brick"); fx.step(0.01)
    fx.dustCloud(at, 20, 2, "brick"); fx.step(0.01)
    expect(pos.updateRanges).toEqual([{ start: 2390 * 3, count: 10 * 3 }, { start: 0, count: 10 * 3 }])
  })
})
