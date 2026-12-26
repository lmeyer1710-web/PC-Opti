import { describe, expect, it } from "vitest"
import { buildChurch } from "./buildings"
import { LocalWorld, makeWorld, nlerp, threadsFor } from "./physics-host"

describe("where the physics runs", () => {
  it("picks a thread count from the setting and the machine, and falls back to one without workers", () => {
    expect(threadsFor("main", 16, true)).toBe(1)
    expect(threadsFor("auto", 16, true)).toBe(13)
    expect(threadsFor("auto", 32, true)).toBe(13)
    expect(threadsFor("auto", 4, true)).toBe(2)
    expect(threadsFor(4, 16, true)).toBe(4)
    expect(threadsFor("auto", 16, false)).toBe(1)
    expect(threadsFor(40, 16, true)).toBe(16)
  })

  it("runs on the page itself where there are no workers (as in tests), with the same surface", () => {
    const w = makeWorld(1, "auto")
    expect(w.threads).toBe(1)
    expect(w).toBeInstanceOf(LocalWorld)
    const id = [...w.pieces.keys()][0]
    expect(Number.isFinite(w.transform(id).y)).toBe(true)
    w.step(1 / 60)
    expect(w.stats().bodies).toBeGreaterThan(0)
  })

  it("reports pieces that haven't moved with a number that stays the same until they do", () => {
    const w = new LocalWorld([buildChurch({ x: 0, z: 0 }, 1)])
    const id = [...w.pieces.keys()][10]
    const before = w.stillKey(id)
    expect(before).toBeGreaterThan(0)
    w.step(1 / 60)
    expect(w.stillKey(id)).toBe(before)
    w.detonate(w.transform(id), 1)
    for (let i = 0; i < 5; i++) w.step(1 / 60)
    expect(w.pieces.has(id) ? w.stillKey(id) : 0).not.toBe(before)
  })

  it("blends positions and rotations between two steps, the short way round", () => {
    const a = [0, 0, 0, 0, 0, 0, 1, 0], b = [2, 4, 6, 0, 0, Math.SQRT1_2, Math.SQRT1_2, 0]
    const out = { x: 0, y: 0, z: 0, qx: 0, qy: 0, qz: 0, qw: 1 }
    nlerp(a, 0, b, 0, 0.5, out)
    expect([out.x, out.y, out.z]).toEqual([1, 2, 3])
    expect(Math.hypot(out.qx, out.qy, out.qz, out.qw)).toBeCloseTo(1)
    expect(out.qz).toBeGreaterThan(0)
    const flipped = [0, 0, 0, 0, 0, -Math.SQRT1_2, -Math.SQRT1_2, 0]
    nlerp(a, 0, flipped, 0, 0.5, out)
    expect(out.qw).toBeGreaterThan(0.9)
  })
})

describe("weighing helpers", () => {
  it("starts with one and asks for more only while every helper is busy, up to the most allowed", async () => {
    const { makePool } = await import("./weigh-pool")
    type L = (e: MessageEvent) => void
    const fake = () => {
      const ls: L[] = []
      return { sent: [] as unknown[], addEventListener: (_: "message", f: L) => { ls.push(f) }, postMessage(m: { ask: number }) { this.sent.push(m); queueMicrotask(() => ls.forEach((f) => f({ data: { ask: m.ask, result: { strains: [], unsupported: [], overturn: [] } } } as MessageEvent))) } }
    }
    let grows = 0
    const first = fake()
    const pool = makePool([first], () => { grows++; pool.add(fake()) }, 3)
    const job = { pieces: [], joints: [] }
    await pool.weigh([job])
    expect(grows).toBe(0)
    await pool.weigh([job, job, job, job])
    expect(pool.size).toBeGreaterThan(1)
    expect(pool.size).toBeLessThanOrEqual(3)
  })
})
