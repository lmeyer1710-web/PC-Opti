import { describe, expect, it } from "vitest"
import { PassRecorder } from "./passes"

const feed = (r: PassRecorder, ms: number, seconds: number) => { for (let t = 0; t < seconds * 1000; t += ms) r.record(ms) }

describe("repeatable run", () => {
  it("throws the warm-up away, then measures each pass on its own", () => {
    const r = new PassRecorder({ warmupSec: 5, passSec: 10, passes: 3 })
    expect(r.phase).toBe("warmup")
    feed(r, 100, 5)
    expect(r.phase).toBe("pass")
    feed(r, 20, 10); feed(r, 25, 10); feed(r, 20, 10)
    expect(r.phase).toBe("done")
    const res = r.result!
    expect(res.passes.length).toBe(3)
    expect(res.passes[0].avgMs).toBeCloseTo(20, 0)
    expect(res.passes[1].avgMs).toBeCloseTo(25, 0)
    expect(res.passes[0].fps).toBeCloseTo(50, 0)
  })

  it("reports the spread between passes as a share of the mean", () => {
    const r = new PassRecorder({ warmupSec: 1, passSec: 4, passes: 3 })
    feed(r, 50, 1); feed(r, 20, 4); feed(r, 20, 4); feed(r, 20, 4)
    expect(r.result!.spreadPct).toBeCloseTo(0, 5)
    const r2 = new PassRecorder({ warmupSec: 1, passSec: 4, passes: 3 })
    feed(r2, 50, 1); feed(r2, 20, 4); feed(r2, 22, 4); feed(r2, 18, 4)
    expect(r2.result!.spreadPct).toBeCloseTo(((22 - 18) / 20) * 100, 0)
  })

  it("shows how far along it is, and ignores frames once finished", () => {
    const r = new PassRecorder({ warmupSec: 2, passSec: 2, passes: 2 })
    expect(r.progress).toBe(0)
    feed(r, 100, 3)
    expect(r.progress).toBeCloseTo(0.5, 1)
    feed(r, 100, 3)
    expect(r.progress).toBe(1)
    const before = JSON.stringify(r.result)
    feed(r, 500, 5)
    expect(JSON.stringify(r.result)).toBe(before)
  })

  it("can be cancelled and then has no result", () => {
    const r = new PassRecorder({ warmupSec: 1, passSec: 1, passes: 1 })
    feed(r, 100, 1.5)
    r.cancel()
    expect(r.phase).toBe("cancelled")
    expect(r.result).toBeNull()
  })
})
