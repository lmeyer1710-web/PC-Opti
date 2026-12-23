import { describe, expect, it } from "vitest"
import { Rubble } from "./rubble"
import { buildCrane, buildHouse, buildTower, buildBridge, buildWall, type Structure } from "./structure"

// Physics cost of the demolition mode: milliseconds of CPU per 1/60 s step, against the 3 ms budget in
// lathe/block-city-physics-budget.md. Run it with `BENCH=1 npx vitest run src/stress/rubble.bench.test.tsx`.
// Without BENCH it only runs a tiny smoke case, so CI stays quick.
const BENCH = !!process.env.BENCH
const BUDGET_MS = 3

const city = (detail: number): Structure[] => [
  buildTower({ x: -12, z: 0 }, detail, 0),
  buildHouse({ x: 0, z: 0 }, detail, 1000),
  buildBridge({ x: 12, z: 0 }, detail, 2000),
  buildCrane({ x: 0, z: 14 }, detail, 4000),
  buildWall({ x: -12, z: 14 }, detail, 6000),
]

const pct = (xs: number[], p: number) => [...xs].sort((a, b) => a - b)[Math.min(xs.length - 1, Math.floor(xs.length * p))]

function measure(detail: number, warm: number, steps: number) {
  const structures = city(detail)
  const pieces = structures.reduce((n, s) => n + s.pieces.length, 0)
  const r = new Rubble(structures)
  for (let i = 0; i < warm; i++) r.step(1 / 60)
  const t0 = performance.now()
  for (const at of [{ x: -12, y: 1, z: 0 }, { x: 0, y: 1, z: 0 }, { x: 12, y: 1, z: 0 }, { x: 0, y: 1, z: 14 }]) r.detonate(at, 1)
  const blastMs = performance.now() - t0
  const ms: number[] = []
  for (let i = 0; i < steps; i++) { const a = performance.now(); r.step(1 / 60); ms.push(performance.now() - a) }
  const s = r.stats()
  return { detail, pieces, bodies: s.bodies, blastMs, median: pct(ms, 0.5), p95: pct(ms, 0.95), max: Math.max(...ms) }
}

describe("rubble step cost", () => {
  it("smoke: a small city steps and detonates", () => {
    const m = measure(1, 5, 20)
    expect(m.pieces).toBeGreaterThan(0)
    expect(Number.isFinite(m.median)).toBe(true)
  })

  it.skipIf(!BENCH)("reports ms per step by detail level", { timeout: 300000 }, () => {
    const rows = [1, 2, 3, 4].map((d) => measure(d, 60, 600))
    console.log(JSON.stringify(rows.map((r) => ({ detail: r.detail, pieces: r.pieces, bodies: r.bodies, "blast ms": +r.blastMs.toFixed(1), "median ms": +r.median.toFixed(2), "p95 ms": +r.p95.toFixed(2), "max ms": +r.max.toFixed(1), "over budget": r.p95 > BUDGET_MS }))))
  })
})
