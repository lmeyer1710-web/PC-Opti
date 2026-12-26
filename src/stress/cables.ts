// Electrical infrastructure: power lines strung between wooden poles round the square and down to the buildings, and
// conduit runs along each floor inside the big buildings, from column to column. A cable is tied to two pieces and
// follows them. It sags between them while they stay put; when they move apart further than the cable can stretch,
// or one of them is blown away, it rips with a blue-white arc, and the loose end swings down and lies on the ground,
// still crackling for a while. A pole's transformer that comes down goes up in a bigger flash.
//
// Cables don't take part in the rigid-body physics: an intact one is a sagging curve between its two ends, and a
// broken one is a short chain of points moved by gravity and kept at its length (Verlet), which is cheap and swings
// convincingly.

import { Color, CylinderGeometry, InstancedMesh, Matrix4, MeshStandardMaterial, Quaternion, Vector3, type Scene } from "three"
import type { Fx } from "./fx"
import type { PhysicsWorld } from "./physics-host"
import { POLES, TRANSFORMER_POLE } from "./layout"
import type { Piece, Structure } from "./structure"

/** Where one end of a cable is tied: a piece, and the point on it relative to its centre (as built, unrotated). */
interface End { id: number; ox: number; oy: number; oz: number }

interface Cable {
  a: End; b: End
  /** Its length when slack: a little more than the distance between its ends as built. */
  rest: number
  thick: number
  broken: boolean
  /** After it rips: the chain of points from the end still tied (if any) to the free end. */
  rope?: { p: Float32Array; q: Float32Array; pinned: End | null; crackle: number; until: number }
}

/** Segments an intact cable is drawn with, and points in a broken one. */
const SEG = 12
const ROPE = 9
/** How far past its slack length a cable stretches before it rips. */
const STRETCH = 1.12

/** Where a point on a piece is now. */
function endAt(world: PhysicsWorld, e: End, out: Vector3): boolean {
  if (!world.pieces.has(e.id)) return false
  const t = world.transform(e.id)
  // Rotate the offset by the piece's rotation (q · v · q⁻¹, written out).
  const { qx, qy, qz, qw } = t
  const ix = qw * e.ox + qy * e.oz - qz * e.oy, iy = qw * e.oy + qz * e.ox - qx * e.oz, iz = qw * e.oz + qx * e.oy - qy * e.ox, iw = -qx * e.ox - qy * e.oy - qz * e.oz
  out.set(t.x + ix * qw + iw * -qx + iy * -qz - iz * -qy, t.y + iy * qw + iw * -qy + iz * -qx - ix * -qz, t.z + iz * qw + iw * -qz + ix * -qy - iy * -qx)
  return true
}

/** The piece nearest a point, from a list, and the point relative to it. */
function tie(pieces: Piece[], x: number, y: number, z: number): End | null {
  let best: Piece | null = null, d = Infinity
  for (const p of pieces) {
    const dx = Math.max(0, Math.abs(x - p.x) - p.sx / 2), dy = Math.max(0, Math.abs(y - p.y) - p.sy / 2), dz = Math.max(0, Math.abs(z - p.z) - p.sz / 2)
    const k = dx * dx + dy * dy + dz * dz
    if (k < d) { d = k; best = p }
  }
  return best && d < 1.5 ? { id: best.id, ox: x - best.x, oy: y - best.y, oz: z - best.z } : null
}

/** Spans between poles (indices into POLES), each strung with three wires. */
const SPANS = [[0, 1], [1, 2], [0, 3], [3, 4]] as const
/** Service drops from a pole's crossarm to a building: the pole, and a point on the building's face. */
const DROPS = [
  { pole: 0, at: [-16, 8, -8.9] }, { pole: 1, at: [8, 7, -18.5] }, { pole: 2, at: [19.1, 6, -2] }, { pole: 3, at: [-19.6, 5, 13] }, { pole: 4, at: [2, 11, 22.6] },
] as const
/** Height of the crossarm on a pole. */
export const ARM_Y = 7.6

export class Cables {
  private cables: Cable[] = []
  private mesh: InstancedMesh
  private m4 = new Matrix4(); private q = new Quaternion(); private up = new Vector3(0, 1, 0)
  private a = new Vector3(); private b = new Vector3(); private c = new Vector3(); private d = new Vector3(); private s = new Vector3()
  private transformer: { id: number; gone: boolean } | null = null
  private clock = 0
  /** How many cables have ripped since the block was built. */
  ripped = 0
  constructor(scene: Scene, private fx: Fx, private flash: (at: Vector3, color: number) => void, private rand: () => number) {
    const geo = new CylinderGeometry(1, 1, 1, 5, 1, true)
    this.mesh = new InstancedMesh(geo, new MeshStandardMaterial({ color: 0x1b1a19, roughness: 0.55, metalness: 0.1 }), 2000)
    this.mesh.count = 0
    this.mesh.frustumCulled = false
    this.mesh.castShadow = true
    this.mesh.setColorAt(0, new Color(1, 1, 1))
    scene.add(this.mesh)
  }

  /** Strings the cables for a newly built block. */
  build(structures: Structure[]) {
    this.cables = []; this.ripped = 0; this.transformer = null
    const all = structures.flatMap((s) => s.pieces)
    const poles = structures.filter((s) => s.name === "pole")
    const arm = (k: number, along: number) => {
      const pole = poles[k]
      if (!pole) return null
      const bar = pole.pieces.find((p) => p.kind === "beam")
      return bar ? tie(pole.pieces, bar.x + along, bar.y + bar.sy / 2 + 0.02, bar.z) : null
    }
    const add = (a: End | null, b: End | null, slack: number, thick: number) => {
      if (!a || !b) return
      const pa = all.find((p) => p.id === a.id)!, pb = all.find((p) => p.id === b.id)!
      const len = Math.hypot(pa.x + a.ox - pb.x - b.ox, pa.y + a.oy - pb.y - b.oy, pa.z + a.oz - pb.z - b.oz)
      if (len < 0.5) return
      this.cables.push({ a, b, rest: len * slack, thick, broken: false })
    }
    for (const [i, j] of SPANS) for (const along of [-0.95, 0, 0.95]) add(arm(i, along), arm(j, along), 1.03, 0.022)
    for (const d of DROPS) add(arm(d.pole, 0.5), tie(all, d.at[0], d.at[1], d.at[2]), 1.06, 0.03)
    // Conduit along each floor of the big buildings: from the top of each column to the next one along.
    for (const s of structures) {
      if (!s.label || s.name === "church") continue
      const cols = s.pieces.filter((p) => p.bearing && (p.material === "concrete" || p.material === "steel" || p.material === "brick") && p.sy > 1)
      const floors = new Map<number, Piece[]>()
      for (const p of cols) { const k = Math.round((p.y + p.sy / 2) * 2); const l = floors.get(k); if (l) l.push(p); else floors.set(k, [p]) }
      let n = 0
      for (const list of floors.values()) {
        list.sort((p, q) => p.z - q.z || p.x - q.x)
        for (let k = 0; k + 1 < list.length && n < 48; k++) {
          const p = list[k], q = list[k + 1]
          if (Math.abs(p.z - q.z) > 0.6 || q.x - p.x < 2 || q.x - p.x > 8) continue
          const y = p.y + p.sy / 2 - 0.25
          add({ id: p.id, ox: p.sx / 2, oy: y - p.y, oz: 0 }, { id: q.id, ox: -q.sx / 2, oy: y - q.y, oz: 0 }, 1.015, 0.035)
          n++
        }
      }
    }
    const tp = poles[TRANSFORMER_POLE]?.pieces.find((p) => p.material === "steel")
    if (tp) this.transformer = { id: tp.id, gone: false }
  }

  step(dt: number, world: PhysicsWorld) {
    this.clock += dt
    let n = 0
    for (const cab of this.cables) {
      if (!cab.broken) {
        const okA = endAt(world, cab.a, this.a), okB = endAt(world, cab.b, this.b)
        const len = okA && okB ? this.a.distanceTo(this.b) : Infinity
        if (len > cab.rest * STRETCH) { this.rip(cab, okA, okB); }
        else {
          // Sag of a parabola whose arc is the cable's slack length over the gap: s = √(3·L·(R − L) / 8).
          const sag = Math.sqrt(Math.max(0, (3 * len * (cab.rest - len)) / 8))
          let px = this.a.x, py = this.a.y, pz = this.a.z
          for (let k = 1; k <= SEG; k++) {
            const t = k / SEG
            const x = this.a.x + (this.b.x - this.a.x) * t, z = this.a.z + (this.b.z - this.a.z) * t
            const y = this.a.y + (this.b.y - this.a.y) * t - sag * 4 * t * (1 - t)
            n = this.segment(n, px, py, pz, x, y, z, cab.thick)
            px = x; py = y; pz = z
          }
          continue
        }
      }
      n = this.swing(cab, dt, world, n)
    }
    this.mesh.count = n
    this.mesh.instanceMatrix.needsUpdate = true
    // A transformer knocked off its pole, or blown apart, goes up in a big flash and smokes.
    if (this.transformer && !this.transformer.gone) {
      const id = this.transformer.id
      const moving = world.pieces.has(id) && world.stillKey(id) === 0 && endAt(world, { id, ox: 0, oy: 0, oz: 0 }, this.c) && this.c.y < ARM_Y - 1.6
      if (!world.pieces.has(id) || moving) {
        this.transformer.gone = true
        if (!world.pieces.has(id)) this.c.set(POLES[TRANSFORMER_POLE].x, ARM_Y - 1.2, POLES[TRANSFORMER_POLE].z)
        this.fx.arc(this.c, 160)
        this.fx.smokePlume(this.c, 18)
        this.flash(this.c.clone(), 0x9fc4ff)
      }
    }
  }

  /** A cable rips: sparks where it let go, and the rest hangs from whichever end is still tied, as a swinging chain. */
  private rip(cab: Cable, okA: boolean, okB: boolean) {
    cab.broken = true
    this.ripped++
    // It lets go at the end that moved (or was blown away); the other end keeps hold.
    const keepA = okA && (!okB || this.rand() < 0.5)
    const held = keepA ? cab.a : okB ? cab.b : null
    const from = keepA ? this.a : this.b, to = keepA ? this.b : this.a
    const p = new Float32Array(ROPE * 3), q = new Float32Array(ROPE * 3)
    for (let k = 0; k < ROPE; k++) {
      const t = k / (ROPE - 1)
      const x = from.x + (to.x - from.x) * t * 0.92, y = from.y + (to.y - from.y) * t * 0.92, z = from.z + (to.z - from.z) * t * 0.92
      p.set([x, y, z], k * 3); q.set([x, y, z], k * 3)
    }
    cab.rope = { p, q, pinned: held, crackle: 0.2, until: this.clock + 5 + this.rand() * 5 }
    const at = new Vector3(p[(ROPE - 1) * 3], p[(ROPE - 1) * 3 + 1], p[(ROPE - 1) * 3 + 2])
    this.fx.arc(at, 40)
    if (this.rand() < 0.5) this.flash(at, 0xa8ccff)
  }

  /** Moves a broken cable's chain one step and draws it. Its free end crackles for a few seconds after it rips. */
  private swing(cab: Cable, dt: number, world: PhysicsWorld, n: number) {
    const r = cab.rope!
    const seg = cab.rest / (ROPE - 1), g = 9.8 * dt * dt
    if (r.pinned && !endAt(world, r.pinned, this.a)) r.pinned = null
    for (let k = 0; k < ROPE; k++) {
      const o = k * 3
      if (k === 0 && r.pinned) { r.p[o] = r.q[o] = this.a.x; r.p[o + 1] = r.q[o + 1] = this.a.y; r.p[o + 2] = r.q[o + 2] = this.a.z; continue }
      const x = r.p[o], y = r.p[o + 1], z = r.p[o + 2]
      r.p[o] += (x - r.q[o]) * 0.985; r.p[o + 1] += (y - r.q[o + 1]) * 0.985 - g; r.p[o + 2] += (z - r.q[o + 2]) * 0.985
      r.q[o] = x; r.q[o + 1] = y; r.q[o + 2] = z
    }
    for (let it = 0; it < 6; it++) for (let k = 0; k + 1 < ROPE; k++) {
      const o = k * 3, u = o + 3
      const dx = r.p[u] - r.p[o], dy = r.p[u + 1] - r.p[o + 1], dz = r.p[u + 2] - r.p[o + 2]
      const l = Math.hypot(dx, dy, dz) || 1e-6, f = (l - seg) / l
      const wa = k === 0 && r.pinned ? 0 : 0.5, wb = 1 - wa
      r.p[o] += dx * f * wa; r.p[o + 1] += dy * f * wa; r.p[o + 2] += dz * f * wa
      r.p[u] -= dx * f * wb; r.p[u + 1] -= dy * f * wb; r.p[u + 2] -= dz * f * wb
    }
    // Lying on the ground: no lower than its own thickness, and the ground holds it back.
    for (let k = 0; k < ROPE; k++) { const o = k * 3; if (r.p[o + 1] < 0.04) { r.p[o + 1] = 0.04; r.q[o] = r.p[o] * 0.4 + r.q[o] * 0.6; r.q[o + 2] = r.p[o + 2] * 0.4 + r.q[o + 2] * 0.6 } }
    if (this.clock < r.until) {
      r.crackle -= dt
      if (r.crackle <= 0) {
        r.crackle = 0.15 + this.rand() * 0.8
        const e = (ROPE - 1) * 3
        this.d.set(r.p[e], r.p[e + 1], r.p[e + 2])
        this.fx.arc(this.d, 6 + Math.floor(this.rand() * 10))
      }
    }
    for (let k = 0; k + 1 < ROPE; k++) { const o = k * 3; n = this.segment(n, r.p[o], r.p[o + 1], r.p[o + 2], r.p[o + 3], r.p[o + 4], r.p[o + 5], cab.thick) }
    return n
  }

  /** One straight piece of cable from one point to the next, as a thin cylinder. */
  private segment(n: number, x0: number, y0: number, z0: number, x1: number, y1: number, z1: number, thick: number) {
    if (n >= this.mesh.instanceMatrix.count) return n
    this.d.set(x1 - x0, y1 - y0, z1 - z0)
    const len = this.d.length()
    if (len < 1e-4) return n
    this.q.setFromUnitVectors(this.up, this.d.divideScalar(len))
    this.c.set((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2)
    this.s.set(thick, len * 1.02, thick)
    this.m4.compose(this.c, this.q, this.s)
    this.mesh.setMatrixAt(n, this.m4)
    return n + 1
  }

  /** How many cables are strung (for tests). */
  get count() { return this.cables.length }
  get brokenCount() { return this.cables.filter((c) => c.broken).length }
}
