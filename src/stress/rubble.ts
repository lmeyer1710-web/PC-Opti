// Makes the buildings move. Pieces that are still joined together behave as one rigid body (so a standing tower is
// perfectly stable), and everything about falling comes from ordinary physics: take away supports on one side and the
// centre of mass is no longer over what is left, so the whole thing tips that way. When a falling part hits something
// hard, the joints round the impact wear down, and when they break the group splits into smaller rigid bodies.
import * as CANNON from "cannon-es"
import { DESTROY_RADIUS, MATERIALS, blast, components, materialOf, type Joint, type Material, type Piece, type Structure, type Vec } from "./structure"
import { GROUND, plainPiece, weighJob, type SupportJob, type SupportPiece, type SupportResult } from "./support"
import type { WeighPool } from "./weigh-pool"
import { useGridNarrowphase } from "./narrow"

/** Impact speed, in world units a second, below which hitting something does no harm. */
export const SAFE_IMPACT = 3
const IMPACT_DAMAGE = 14
/** The softest knock any material notices (glass). */
const MIN_SAFE = Math.min(...Object.values(MATERIALS).map((m) => m.safeImpact))

/** Something worth showing: a joint snapping, a pane shattering, a hard knock, a joint creaking under too much weight. */
export interface RubbleEvent {
  kind: "break" | "shatter" | "impact" | "creak" | "split"
  material: Material
  x: number; y: number; z: number
  /** How big it was: impact speed in m/s for knocks, the size of the piece for the rest. */
  size: number
  /** For a knock, the weight of the body that hit. */
  mass?: number
  /** For a split: the piece that broke up and the pieces that took its place (already in `pieces`). */
  parent?: number
  children?: number[]
}

/** How many new pieces breaking up may add, per material, so whatever draws them can keep room for them. */
export type SpareRoom = Partial<Record<Material, number>>

/** Smallest piece, in cubic metres, that still breaks into smaller ones; and how many times a piece may break up. */
export const MIN_SPLIT_VOLUME = 0.08
export const MAX_GENERATIONS = 2

/** Milliseconds of physics a frame may take before the rest of that frame's time is dropped (see step). */
export const STEP_BUDGET_MS = 14

/** Seconds between load checks on buildings that have changed. */
export const SUPPORT_EVERY = 0.2

/** The weaker of two materials, by joint strength: it is the one that gives. */
const weaker = (a: Material, b: Material) => (MATERIALS[a].joint <= MATERIALS[b].joint ? a : b)

export interface PieceTransform { x: number; y: number; z: number; qx: number; qy: number; qz: number; qw: number }

interface Member { body: CANNON.Body; offset: CANNON.Vec3 }

export class Rubble {
  world = new CANNON.World({ gravity: new CANNON.Vec3(0, -9.82, 0) })
  /** Seeded, so the same charges bring the same things down every run. */
  private seed = 12345
  private rand() { this.seed = (this.seed * 1664525 + 1013904223) >>> 0; return this.seed / 4294967296 }
  pieces = new Map<number, Piece>()
  /** Joints that have not broken. */
  joints: Joint[] = []
  private members = new Map<number, Member>()
  private bodyPieces = new Map<CANNON.Body, number[]>()
  private hits = new Map<number, number>()
  private hitAt = new Map<number, CANNON.Vec3>()
  /** What happened since the renderer last took them (it empties this). Capped, so nobody listening costs nothing. */
  events: RubbleEvent[] = []
  /** Bodies whose shape changed since their load was last checked. */
  private dirty = new Set<CANNON.Body>()
  private supportClock = 0
  private shapes = new Map<number, CANNON.Box>()
  private spare: SpareRoom
  private nextId = 1_000_000
  /** How many times each piece's line has broken up (pieces from a split). */
  private generation = new Map<number, number>()
  /** The glass in each body, which bursts when the body is knocked about or left on its own. */
  private glassOf = new Map<CANNON.Body, number[]>()
  /** Joints that have broken because they were carrying too much, since the start. */
  overloads = 0
  /** Helper threads that weigh buildings, when there are any (see weigh-pool.ts). */
  pool: WeighPool | null = null
  /** Bodies out being weighed by the helpers. */
  private weighing = new Set<CANNON.Body>()
  /** A number for each body, so whatever draws the pieces can tell which have stayed put. */
  private serials = new WeakMap<CANNON.Body, number>()
  private nextSerial = 1

  /** `spare` is how many pieces breaking up may add, per material (none for a material left out). */
  constructor(structures: Structure[], spare: SpareRoom = {}) {
    this.spare = { ...spare }
    useGridNarrowphase(this.world)
    this.world.allowSleep = true
    ;(this.world.solver as CANNON.GSSolver).iterations = 14
    this.world.defaultContactMaterial.friction = 0.7
    this.world.defaultContactMaterial.restitution = 0.02
    const ground = new CANNON.Body({ mass: 0, shape: new CANNON.Plane() })
    ground.quaternion.setFromEuler(-Math.PI / 2, 0, 0)
    this.world.addBody(ground)
    for (const s of structures) {
      for (const p of s.pieces) this.pieces.set(p.id, p)
      this.joints.push(...s.joints)
    }
    // Start each building as one body at rest.
    for (const p of this.pieces.values()) if (p.anchored) this.makeStatic(p)
    for (const group of components([...this.pieces.keys()].filter((id) => !this.pieces.get(id)!.anchored), this.solidJoints())) {
      const b = this.makeBody(group, { pos: new CANNON.Vec3(), q: new CANNON.Quaternion(), v: new CANNON.Vec3(), w: new CANNON.Vec3() }, (id) => this.restPosition(id))
      b.sleep()
    }
  }

  /** Joints between pieces that can move. A bolted-down piece does not carry what stands on it away with it. */
  private solidJoints() { return this.joints.filter((j) => !this.pieces.get(j.a)?.anchored && !this.pieces.get(j.b)?.anchored) }

  private makeStatic(p: Piece) {
    const body = new CANNON.Body({ mass: 0 })
    body.addShape(new CANNON.Box(new CANNON.Vec3(p.sx / 2, p.sy / 2, p.sz / 2)))
    body.position.set(p.x, p.y, p.z)
    this.world.addBody(body)
    this.members.set(p.id, { body, offset: new CANNON.Vec3() })
    this.bodyPieces.set(body, [p.id])
  }

  private restPosition(id: number) { const p = this.pieces.get(id)!; return new CANNON.Vec3(p.x, p.y, p.z) }

  /**
   * The body a piece belongs to when that body cannot be moving (asleep, or fixed in place), or null when it may be.
   * Lets the drawing skip pieces it has already put where they are.
   */
  stillBody(id: number): object | null {
    const b = this.members.get(id)?.body
    return b && (b.type !== CANNON.Body.DYNAMIC || b.sleepState === CANNON.Body.SLEEPING) ? b : null
  }

  /**
   * A number for the body a piece belongs to when that body cannot be moving (asleep, or fixed in place); 0 when it may
   * be. The same number means the piece hasn't moved since.
   */
  stillKey(id: number): number {
    const b = this.members.get(id)?.body
    if (!b || (b.type === CANNON.Body.DYNAMIC && b.sleepState !== CANNON.Body.SLEEPING)) return 0
    let n = this.serials.get(b)
    if (n === undefined) { n = this.nextSerial++; this.serials.set(b, n) }
    return n
  }

  /** Where a piece is now. */
  transform(id: number): PieceTransform {
    const m = this.members.get(id)!
    const q = m.body.quaternion
    const o = q.vmult(m.offset)
    return { x: m.body.position.x + o.x, y: m.body.position.y + o.y, z: m.body.position.z + o.z, qx: q.x, qy: q.y, qz: q.z, qw: q.w }
  }

  private worldPos(id: number) { const t = this.transform(id); return new CANNON.Vec3(t.x, t.y, t.z) }

  /** Builds one rigid body from pieces, keeping the motion of the body they came from. */
  private makeBody(ids: number[], from: { pos: CANNON.Vec3; q: CANNON.Quaternion; v: CANNON.Vec3; w: CANNON.Vec3 }, at: (id: number) => CANNON.Vec3): CANNON.Body {
    let M = 0
    const com = new CANNON.Vec3()
    for (const id of ids) { const m = this.pieces.get(id)!.mass, p = at(id); M += m; com.x += p.x * m; com.y += p.y * m; com.z += p.z * m }
    com.scale(1 / M, com)
    // Small bits of rubble settle (and stop costing anything) sooner; a big piece that may be starting to tip is given longer.
    const body = new CANNON.Body({ mass: M, linearDamping: 0.02, angularDamping: 0.06, allowSleep: true, sleepSpeedLimit: ids.length <= 4 ? 0.5 : 0.3, sleepTimeLimit: ids.length <= 4 ? 0.6 : 0.8 })
    body.position.copy(com)
    body.quaternion.copy(from.q)
    const inv = from.q.inverse()
    const glass: number[] = []
    let ix = 0, iy = 0, iz = 0
    for (const id of ids) {
      const p = this.pieces.get(id)!
      const off = inv.vmult(at(id).vsub(com))
      // A piece keeps its shape from body to body: making a box shape is slow, and a building splits many times as it falls.
      let shape = this.shapes.get(id)
      if (!shape) { shape = new CANNON.Box(new CANNON.Vec3(p.sx / 2, p.sy / 2, p.sz / 2)); (shape as unknown as { pieceId: number }).pieceId = id; this.shapes.set(id, shape) }
      // Glass holds nothing up: a slab that loses its columns goes straight through the shop windows (which then burst).
      if (MATERIALS[materialOf(p)].shatters) { shape.collisionResponse = false; glass.push(id) }
      // body.addShape would work out the bounding radius again for every shape (slow for a building of a thousand
      // pieces), so the shapes go in directly and the radius is worked out once below.
      body.shapes.push(shape); body.shapeOffsets.push(off); body.shapeOrientations.push(new CANNON.Quaternion()); shape.body = body
      this.members.set(id, { body, offset: off })
      ix += (p.mass / 12) * (p.sy * p.sy + p.sz * p.sz) + p.mass * (off.y * off.y + off.z * off.z)
      iy += (p.mass / 12) * (p.sx * p.sx + p.sz * p.sz) + p.mass * (off.x * off.x + off.z * off.z)
      iz += (p.mass / 12) * (p.sx * p.sx + p.sy * p.sy) + p.mass * (off.x * off.x + off.y * off.y)
    }
    body.updateMassProperties(); body.updateBoundingRadius(); body.aabbNeedsUpdate = true
    // That worked the inertia out from a box round the lot; the real sum of the pieces is better.
    body.inertia.set(ix, iy, iz)
    body.invInertia.set(1 / ix, 1 / iy, 1 / iz)
    body.updateInertiaWorld(true)
    const r = com.vsub(from.pos)
    from.w.cross(r, body.velocity)
    body.velocity.vadd(from.v, body.velocity)
    body.angularVelocity.copy(from.w)
    this.world.addBody(body)
    this.bodyPieces.set(body, [...ids])
    this.dirty.add(body)
    if (glass.length) this.glassOf.set(body, glass)
    return body
  }

  private emit(e: RubbleEvent) { if (this.events.length < 600) this.events.push(e) }

  private materialAt(id: number): Material { const p = this.pieces.get(id); return p ? materialOf(p) : "wood" }

  /** Tells the renderer about joints that have just failed, at the middle of each. */
  private noteBreaks(dead: Joint[]) {
    for (const j of dead.slice(0, 120)) {
      if (!this.members.has(j.a) || !this.members.has(j.b)) continue
      const a = this.worldPos(j.a), b = this.worldPos(j.b)
      const pa = this.pieces.get(j.a)!, pb = this.pieces.get(j.b)!
      this.emit({ kind: "break", material: weaker(materialOf(pa), materialOf(pb)), x: (a.x + b.x) / 2, y: (a.y + b.y) / 2, z: (a.z + b.z) / 2, size: Math.cbrt(Math.min(pa.sx * pa.sy * pa.sz, pb.sx * pb.sy * pb.sz)) })
    }
  }

  /** Takes pieces out of the world for good: blown to dust or shattered. */
  private vanish(ids: Iterable<number>) {
    for (const id of ids) {
      const m = this.members.get(id)
      if (!m) continue
      this.world.removeBody(m.body); this.bodyPieces.delete(m.body); this.dirty.delete(m.body); this.glassOf.delete(m.body); this.members.delete(id); this.pieces.delete(id)
    }
  }

  /** Glass that takes a knock, or a blast, doesn't come loose: it shatters, and the shards are only for show. */
  private shatter(ids: number[]) {
    if (!ids.length) return
    for (const id of ids) {
      const p = this.pieces.get(id)
      if (!p || !this.members.has(id)) continue
      const w = this.worldPos(id)
      this.emit({ kind: "shatter", material: materialOf(p), x: w.x, y: w.y, z: w.z, size: Math.max(p.sx, p.sy, p.sz) })
    }
    const freed = new Set(ids.filter((id) => this.members.has(id)))
    this.rebuild(freed, freed, new Map())
    this.vanish(freed)
  }

  /** How many separate bodies hold pieces right now, and how many pieces are on their own. */
  stats() {
    const groups = [...this.bodyPieces.entries()].filter(([b]) => b.type === CANNON.Body.DYNAMIC).map(([, g]) => g)
    return { bodies: groups.length, loose: groups.filter((g) => g.length === 1).length, joints: this.joints.length, largest: Math.max(0, ...groups.map((g) => g.length)) }
  }

  /** Something that was holding things up may be gone, so let everything check whether it still stands. */
  private wakeAll() { for (const b of this.world.bodies) if (b.type === CANNON.Body.DYNAMIC) b.wakeUp() }

  /** Splits every body that holds a piece in `touched` into whatever is still joined, and sets loose the `freed` pieces. */
  private rebuild(touched: Set<number>, freed: Set<number>, push: Map<number, Vec>) {
    const bodies = new Set<CANNON.Body>()
    for (const id of touched) { const m = this.members.get(id); if (m) bodies.add(m.body) }
    const alive = (j: Joint) => !freed.has(j.a) && !freed.has(j.b) && j.health > 0
    this.noteBreaks(this.joints.filter((j) => j.health <= 0 && !freed.has(j.a) && !freed.has(j.b)))
    this.joints = this.joints.filter(alive)
    // The joints that can still hold moving pieces together, by piece, once for every body below.
    const byPiece = new Map<number, Joint[]>()
    for (const j of this.solidJoints()) for (const id of [j.a, j.b]) { const l = byPiece.get(id); if (l) l.push(j); else byPiece.set(id, [j]) }
    for (const body of bodies) {
      if (body.type === CANNON.Body.STATIC) {
        const [id] = this.bodyPieces.get(body)!
        if (freed.has(id)) { this.world.removeBody(body); this.bodyPieces.delete(body); this.members.delete(id); this.pieces.delete(id) }
        continue
      }
      const ids = this.bodyPieces.get(body)!
      const positions = new Map(ids.map((id) => [id, this.worldPos(id)]))
      const from = { pos: body.position.clone(), q: body.quaternion.clone(), v: body.velocity.clone(), w: body.angularVelocity.clone() }
      this.world.removeBody(body)
      this.bodyPieces.delete(body)
      this.dirty.delete(body)
      this.glassOf.delete(body)
      const set = new Set(ids)
      const loose = ids.filter((id) => freed.has(id))
      const kept = ids.filter((id) => !freed.has(id))
      const inner = new Set<Joint>()
      for (const id of kept) for (const j of byPiece.get(id) ?? []) if (set.has(j.a) && set.has(j.b)) inner.add(j)
      const groups = [...components(kept, [...inner]), ...loose.map((id) => [id])]
      for (const g of groups) {
        const nb = this.makeBody(g, from, (id) => positions.get(id)!)
        // The blast's push: a lone plank takes its own; a bigger group takes the average, weighted by weight.
        let px = 0, py = 0, pz = 0, mass = 0
        for (const id of g) { const k = push.get(id); if (!k) continue; const m = this.pieces.get(id)!.mass; px += k.x * m; py += k.y * m; pz += k.z * m; mass += m }
        if (mass > 0) {
          const total = g.reduce((t, id) => t + this.pieces.get(id)!.mass, 0)
          const share = g.length === 1 ? 1 : 0.6
          nb.velocity.x += (px / total) * share; nb.velocity.y += (py / total) * share; nb.velocity.z += (pz / total) * share
          if (g.length === 1) nb.angularVelocity.set((this.rand() - 0.5) * 6, (this.rand() - 0.5) * 6, (this.rand() - 0.5) * 6)
        }
        nb.wakeUp()
      }
    }
    this.wakeAll()
  }

  /** A charge going off. */
  detonate(at: Vec, power = 1) {
    const view: Structure = { name: "all", pieces: [...this.pieces.values()].map((p) => ({ ...p, ...this.worldPos(p.id) })), joints: this.joints }
    const r = blast(view, at, power)
    const glass = r.destroyed.filter((id) => MATERIALS[this.materialAt(id)].shatters)
    this.shatter(glass)
    r.destroyed = r.destroyed.filter((id) => this.pieces.has(id))
    const freed = new Set(r.destroyed)
    const touched = new Set<number>(freed)
    for (const j of this.joints) if (j.health <= 0) { touched.add(j.a); touched.add(j.b) }
    // Pieces already on their own just get pushed.
    for (const [id, k] of r.impulses) {
      const m = this.members.get(id)
      if (m && m.body.type === CANNON.Body.DYNAMIC && (this.bodyPieces.get(m.body)?.length ?? 0) === 1 && !freed.has(id)) { m.body.velocity.x += k.x; m.body.velocity.y += k.y; m.body.velocity.z += k.z; m.body.wakeUp() }
    }
    this.rebuild(touched, freed, r.impulses)
    // Whatever sat right on the charge is splinters, not a plank flying off: take it out, so it can't hold up what stands above it.
    const core = DESTROY_RADIUS * Math.cbrt(power) * 0.65
    for (const id of r.destroyed) {
      const p = this.pieces.get(id), m = this.members.get(id)
      if (!p || !m || (w => Math.hypot(w.x - at.x, w.y - at.y, w.z - at.z))(this.worldPos(id)) >= core * MATERIALS[materialOf(p)].blastReach) continue
      this.vanish([id])
    }
    // What the blast threw clear breaks up as it goes: big brittle pieces come apart into smaller ones.
    for (const id of r.destroyed.slice(0, 12)) { const p = this.pieces.get(id); if (p && MATERIALS[materialOf(p)].brittle && !MATERIALS[materialOf(p)].shatters) this.split(id, true) }
    this.wakeAll()
  }

  /**
   * Wears down every joint of the given pieces by `amount` (fire eating at timber, say). Joints that reach zero break
   * and the buildings they were in split; the rest are weighed again, since a weakened joint carries less.
   */
  weaken(ids: Iterable<number>, amount: number) {
    const set = new Set(ids)
    if (!set.size) return
    const touched = new Set<number>()
    for (const j of this.joints) {
      if (!set.has(j.a) && !set.has(j.b)) continue
      j.health -= amount
      if (j.health <= 0) { touched.add(j.a); touched.add(j.b) }
    }
    for (const id of set) { const m = this.members.get(id); if (m) this.dirty.add(m.body) }
    if (touched.size) this.rebuild(touched, new Set(), new Map())
  }

  /** Removes pieces outright, with no push, as if they had been cut away. Used by tests and for set-ups. */
  remove(ids: number[]) {
    const freed = new Set(ids)
    this.rebuild(freed, freed, new Map())
    // They are gone, not just loose: take their bodies out.
    this.vanish(ids)
  }

  private clock = 0
  private before = new Map<CANNON.Body, { v: CANNON.Vec3; w: CANNON.Vec3 }>()

  /** How fast the two bodies of a contact were closing on each other just before the last step. */
  private closing(c: CANNON.ContactEquation) {
    const speedAt = (b: CANNON.Body, r: CANNON.Vec3) => {
      const s = this.before.get(b)
      if (!s) return new CANNON.Vec3()
      return s.v.vadd(s.w.cross(r))
    }
    return c.ni.dot(speedAt(c.bi, c.ri).vsub(speedAt(c.bj, c.rj)))
  }

  step(dt: number) {
    // At most three steps a frame, so a slow frame can't snowball into ever more work; and once a frame's steps have
    // taken STEP_BUDGET_MS, the rest of its time is dropped, so a heavy moment of a collapse plays a little slower
    // instead of making the picture stutter.
    this.clock = Math.min(this.clock + dt, 3 / 60)
    const start = performance.now()
    while (this.clock >= 1 / 60) {
      if (performance.now() - start > STEP_BUDGET_MS) { this.clock = 0; break }
      this.clock -= 1 / 60
      this.before.clear()
      let awake = 0
      for (const b of this.world.bodies) if (b.type === CANNON.Body.DYNAMIC && b.sleepState !== CANNON.Body.SLEEPING) { awake++; this.before.set(b, { v: b.velocity.clone(), w: b.angularVelocity.clone() }) }
      // Many bodies in motion: the solver does fewer passes (a pile settles a little looser), so the step stays inside its time budget.
      ;(this.world.solver as CANNON.GSSolver).iterations = awake > 120 ? 6 : awake > 50 ? 9 : 14
      this.world.step(1 / 60)
      for (const c of this.world.contacts) {
        const v = this.closing(c)
        if (v <= MIN_SAFE) continue
        for (const [sh, body, r] of [[c.si, c.bi, c.ri], [c.sj, c.bj, c.rj]] as const) {
          const id = (sh as unknown as { pieceId?: number }).pieceId
          if (id !== undefined && v > (this.hits.get(id) ?? 0)) { this.hits.set(id, v); this.hitAt.set(id, body.position.vadd(r)) }
        }
      }
      this.wear()
      this.burst()
      this.supportClock += 1 / 60
      if (this.supportClock >= SUPPORT_EVERY) { this.supportClock = 0; this.checkSupport() }
    }
  }

  /** Windows in a body that is moving fast, or panes that came loose on their own, shatter (a few each step). */
  private burst() {
    if (!this.glassOf.size) return
    const out: number[] = []
    for (const [body, ids] of this.glassOf) {
      const alone = this.bodyPieces.get(body)?.length === ids.length
      if (!alone && (body.sleepState === CANNON.Body.SLEEPING || body.velocity.length() + body.angularVelocity.length() * 2 < 2.5)) continue
      for (const id of ids) if (alone || this.rand() < 0.08) out.push(id)
    }
    this.shatter(out.slice(0, 40))
  }

  /**
   * Weighs every building that changed: a joint carrying more than it can takes damage (all at once for brittle
   * materials, a little each check for wood and steel, which creak and sag first), and when joints break the building
   * splits, so whatever has lost its support falls.
   */
  checkSupport() {
    // Weight resting on a building from other bodies: rubble on a floor, a facade that has come away and leans on a
    // slab. Each body lying on others shares its weight between the pieces it touches. A body that something awake is
    // lying on is weighed again, since what rests on it may have changed.
    const onTop = new Map<CANNON.Body, Map<number, number>>()
    const rests = new Map<CANNON.Body, { below: CANNON.Body; id: number }[]>()
    for (const c of this.world.contacts) {
      for (const [lo, hi, sh, up] of [[c.bi, c.bj, c.si, c.ni.y], [c.bj, c.bi, c.sj, -c.ni.y]] as const) {
        if (up < 0.5 || hi.type !== CANNON.Body.DYNAMIC || lo.type !== CANNON.Body.DYNAMIC) continue
        const id = (sh as unknown as { pieceId?: number }).pieceId
        if (id === undefined) continue
        const l = rests.get(hi); if (l) l.push({ below: lo, id }); else rests.set(hi, [{ below: lo, id }])
        if (hi.sleepState !== CANNON.Body.SLEEPING) this.dirty.add(lo)
      }
    }
    for (const [hi, under] of rests) for (const u of under) {
      let m = onTop.get(u.below); if (!m) onTop.set(u.below, (m = new Map()))
      m.set(u.id, (m.get(u.id) ?? 0) + hi.mass / under.length)
    }
    if (!this.dirty.size) return
    const jobs: SupportJob<CANNON.Body>[] = []
    for (const body of [...this.dirty]) {
      if (!this.bodyPieces.has(body) || body.type !== CANNON.Body.DYNAMIC) { this.dirty.delete(body); continue }
      if (this.weighing.has(body)) continue
      // Still moving: weigh it once it has settled.
      if (body.velocity.length() > 1.2 || body.angularVelocity.length() > 0.6) continue
      const q = body.quaternion
      if (1 - 2 * (q.x * q.x + q.z * q.z) < 0.985) { this.dirty.delete(body); continue }
      const ids = this.bodyPieces.get(body)!
      if (ids.length < 2) { this.dirty.delete(body); continue }
      const set = new Set(ids)
      const pieces: SupportPiece[] = ids.map((id) => ({ ...this.pieces.get(id)!, ...this.worldPos(id) }))
      if (!pieces.some((p) => p.y - p.sy / 2 < GROUND)) { this.dirty.delete(body); continue }
      jobs.push({ body, ids, pieces, joints: this.joints.filter((j) => set.has(j.a) && set.has(j.b)), extra: onTop.get(body) })
    }
    if (!jobs.length) return
    // With helper threads, the weighing happens there and comes back a step or two later; a body that has changed in
    // the meantime (split, or gone) is weighed again from scratch rather than judged on its old shape.
    if (this.pool) {
      for (const job of jobs) this.weighing.add(job.body)
      const sent = jobs.map((job) => ({ pieces: job.pieces.map(plainPiece), joints: job.joints.map((j) => ({ a: j.a, b: j.b, strength: j.strength, health: j.health })), extra: job.extra ? [...job.extra] : undefined }))
      void this.pool.weigh(sent).then((results) => {
        const touched = new Set<number>()
        jobs.forEach((job, k) => {
          this.weighing.delete(job.body)
          if (this.bodyPieces.get(job.body) !== job.ids) return
          this.apply(job, results[k], touched)
        })
        if (touched.size) this.rebuild(touched, new Set(), new Map())
      })
      return
    }
    const touched = new Set<number>()
    for (const job of jobs) this.apply(job, weighJob(job.pieces, job.joints, job.extra), touched)
    if (touched.size) this.rebuild(touched, new Set(), new Map())
  }

  /** Acts on how one building was weighed: overloaded joints wear or break, and what can't hold itself comes away. */
  private apply(job: SupportJob<CANNON.Body>, w: SupportResult, touched: Set<number>) {
    let creaking = false
    for (const s of w.strains) {
      if (s.ratio <= 1) continue
      const j = job.joints[s.joint]
      if (j.health <= 0) continue
      const m = weaker(this.materialAt(j.a), this.materialAt(j.b))
      j.health -= MATERIALS[m].brittle ? j.strength * (s.ratio - 1 + 0.35) : j.strength * (0.06 + 0.2 * Math.min(1, s.ratio - 1))
      if (j.health <= 0) { touched.add(j.a); touched.add(j.b); this.overloads++ }
      else {
        creaking = true
        if (this.rand() < 0.3) { const a = this.worldPos(j.a), b = this.worldPos(j.b); this.emit({ kind: "creak", material: m, x: (a.x + b.x) / 2, y: (a.y + b.y) / 2, z: (a.z + b.z) / 2, size: 1 }) }
      }
    }
    // Whatever reaches out further than it can hold itself comes away from what can hold it, all along the line
    // between them. Its weight was counted above, on the way to the ground, so what it hung from feels it too.
    const unsupported = new Set(w.unsupported)
    if (unsupported.size) for (const j of job.joints) if (unsupported.has(j.a) !== unsupported.has(j.b) && j.health > 0) { j.health = 0; touched.add(j.a); touched.add(j.b); this.overloads++ }
    // A part (a bell tower) whose weight now leans out past what is left under it tears away from the rest and tips.
    for (const o of w.overturn) {
      if (o.ratio <= 1 || !o.cut.length) continue
      for (const k of o.cut) { const j = job.joints[k]; if (j.health > 0) { j.health = 0; touched.add(j.a); touched.add(j.b); this.overloads++ } }
      const a = this.worldPos(job.joints[o.cut[0]].a)
      this.emit({ kind: "creak", material: this.materialAt(job.joints[o.cut[0]].a), x: a.x, y: a.y, z: a.z, size: 3 })
    }
    if (!creaking) this.dirty.delete(job.body)
  }

  /** Impacts wear down the joints of the piece that was hit; when they break, the group splits. */
  private wear() {
    if (!this.hits.size) return
    const hits = this.hits, at = this.hitAt
    this.hits = new Map(); this.hitAt = new Map()
    const touched = new Set<number>()
    const shards: number[] = []
    const splits: [number, boolean][] = []
    const dmg = new Map<number, number>()
    for (const [id, v] of hits) {
      const p = this.pieces.get(id)
      if (!p) continue
      const m = MATERIALS[materialOf(p)]
      if (v <= m.safeImpact) continue
      if (m.shatters) { shards.push(id); continue }
      dmg.set(id, (v - m.safeImpact) * IMPACT_DAMAGE * m.impactDamage)
      const w = at.get(id)
      if (w && v > m.safeImpact + 1.5) this.emit({ kind: "impact", material: materialOf(p), x: w.x, y: w.y, z: w.z, size: v, mass: this.members.get(id)?.body.mass })
      // A hard knock breaks a big brittle piece into smaller ones; a very hard one throws them apart.
      if (m.brittle && v > m.safeImpact * 2 + 2) splits.push([id, v > m.safeImpact * 3 + 4])
    }
    if (dmg.size) for (const j of this.joints) {
      const d = (dmg.get(j.a) ?? 0) + (dmg.get(j.b) ?? 0)
      if (d > 0) { j.health -= d; if (j.health <= 0) { touched.add(j.a); touched.add(j.b) } }
    }
    if (touched.size) this.rebuild(touched, new Set(), new Map())
    this.shatter(shards)
    for (const [id, apart] of splits.slice(0, 6)) this.split(id, apart)
  }

  /**
   * Breaks one piece into four (two by two across its longest sides, or two along a long thin one), in place, so the
   * pieces carry on with the motion the piece had. The new pieces are joined to each other weakly, and take over the
   * piece's joints to its neighbours; with `apart` they come away from each other at once.
   */
  split(id: number, apart: boolean): number[] {
    const p = this.pieces.get(id), m = this.members.get(id)
    if (!p || !m || p.anchored || m.body.type !== CANNON.Body.DYNAMIC) return []
    const mat = materialOf(p)
    if ((this.generation.get(id) ?? 0) >= MAX_GENERATIONS || p.sx * p.sy * p.sz < MIN_SPLIT_VOLUME) return []
    const dims = [p.sx, p.sy, p.sz]
    const axes = [0, 1, 2].sort((a, b) => dims[b] - dims[a])
    const cut = dims[axes[1]] > dims[axes[0]] * 0.35 ? [axes[0], axes[1]] : [axes[0]]
    const n = cut.length === 2 ? 4 : 2
    if ((this.spare[mat] ?? 0) < n) return []
    this.spare[mat]! -= n
    const body = m.body
    const centre = this.worldPos(id)
    const gen = (this.generation.get(id) ?? 0) + 1
    const kids: Piece[] = []
    const local = new CANNON.Vec3(), world = new CANNON.Vec3()
    for (let k = 0; k < n; k++) {
      const size = [...dims]
      const off = [0, 0, 0]
      cut.forEach((ax, c) => { size[ax] = dims[ax] / 2; off[ax] = ((k >> c) & 1 ? 0.25 : -0.25) * dims[ax] })
      local.set(off[0], off[1], off[2])
      body.quaternion.vmult(local, world)
      const kid: Piece = { ...p, id: this.nextId++, x: centre.x + world.x, y: centre.y + world.y, z: centre.z + world.z, sx: size[0], sy: size[1], sz: size[2], mass: p.mass / n, bearing: undefined }
      if (!p.bearing) delete kid.bearing
      kids.push(kid)
      this.pieces.set(kid.id, kid)
      this.generation.set(kid.id, gen)
      // Until the body is rebuilt below, the new piece rides on it where its part of the old piece was.
      const rel = new CANNON.Vec3(kid.x, kid.y, kid.z).vsub(body.position)
      this.members.set(kid.id, { body, offset: body.quaternion.conjugate().vmult(rel) })
    }
    // The old piece's joints go to whichever new piece is nearest the neighbour, at half strength.
    const kidPos = kids.map((k) => new CANNON.Vec3(k.x, k.y, k.z))
    for (const j of this.joints) {
      if (j.a !== id && j.b !== id) continue
      const other = j.a === id ? j.b : j.a
      if (!this.members.has(other)) { j.health = 0; continue }
      const w = this.worldPos(other)
      let best = 0
      kidPos.forEach((kp, i) => { if (kp.distanceTo(w) < kidPos[best].distanceTo(w)) best = i })
      if (j.a === id) j.a = kids[best].id; else j.b = kids[best].id
      j.strength *= 0.5; j.health *= 0.5
    }
    // The new pieces hold each other where they touch: across each cut, the ones that differ only in that cut's bit.
    const face = (k: Piece, ax: number) => (ax === 0 ? k.sy * k.sz : ax === 1 ? k.sx * k.sz : k.sx * k.sy)
    for (let a = 0; a < n; a++) for (let b = a + 1; b < n; b++) {
      const diff = a ^ b
      if (diff !== 1 && diff !== 2) continue
      const ax = cut[diff === 1 ? 0 : 1]
      const strength = (14 + 55 * Math.min(face(kids[a], ax), 0.8)) * MATERIALS[mat].joint * 0.4
      this.joints.push({ a: kids[a].id, b: kids[b].id, strength, health: apart ? 0 : strength })
    }
    const ids = this.bodyPieces.get(body)!
    this.bodyPieces.set(body, [...ids.filter((x) => x !== id), ...kids.map((k) => k.id)])
    this.members.delete(id); this.pieces.delete(id); this.shapes.delete(id)
    this.emit({ kind: "split", material: mat, x: centre.x, y: centre.y, z: centre.z, size: Math.max(...dims), parent: id, children: kids.map((k) => k.id) })
    this.rebuild(new Set(kids.map((k) => k.id)), new Set(), new Map())
    return kids.map((k) => k.id)
  }
}
