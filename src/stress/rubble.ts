// Makes the buildings move. Pieces that are still joined together behave as one rigid body (so a standing tower is
// perfectly stable), and everything about falling comes from ordinary physics: take away supports on one side and the
// centre of mass is no longer over what is left, so the whole thing tips that way. When a falling part hits something
// hard, the joints round the impact wear down, and when they break the group splits into smaller rigid bodies.
import * as CANNON from "cannon-es"
import { DESTROY_RADIUS, MATERIALS, blast, components, materialOf, type Joint, type Material, type Piece, type Structure, type Vec } from "./structure"
import { GROUND, weigh, type SupportPiece } from "./support"

/** Impact speed, in world units a second, below which hitting something does no harm. */
export const SAFE_IMPACT = 3
const IMPACT_DAMAGE = 14
/** The softest knock any material notices (glass). */
const MIN_SAFE = Math.min(...Object.values(MATERIALS).map((m) => m.safeImpact))

/** Something worth showing: a joint snapping, a pane shattering, a hard knock, a joint creaking under too much weight. */
export interface RubbleEvent {
  kind: "break" | "shatter" | "impact" | "creak"
  material: Material
  x: number; y: number; z: number
  /** How big it was: impact speed in m/s for knocks, the size of the piece for the rest. */
  size: number
}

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
  /** The glass in each body, which bursts when the body is knocked about or left on its own. */
  private glassOf = new Map<CANNON.Body, number[]>()
  /** Joints that have broken because they were carrying too much, since the start. */
  overloads = 0

  constructor(structures: Structure[]) {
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
    const body = new CANNON.Body({ mass: M, linearDamping: 0.02, angularDamping: 0.06, allowSleep: true, sleepSpeedLimit: 0.3, sleepTimeLimit: 0.8 })
    body.position.copy(com)
    body.quaternion.copy(from.q)
    const inv = from.q.inverse()
    const glass: number[] = []
    let ix = 0, iy = 0, iz = 0
    for (const id of ids) {
      const p = this.pieces.get(id)!
      const off = inv.vmult(at(id).vsub(com))
      const shape = new CANNON.Box(new CANNON.Vec3(p.sx / 2, p.sy / 2, p.sz / 2))
      ;(shape as unknown as { pieceId: number }).pieceId = id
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
    this.wakeAll()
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
    // At most three steps a frame, so a slow frame can't snowball into ever more work.
    this.clock = Math.min(this.clock + dt, 3 / 60)
    while (this.clock >= 1 / 60) {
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
    const touched = new Set<number>()
    for (const body of [...this.dirty]) {
      if (!this.bodyPieces.has(body) || body.type !== CANNON.Body.DYNAMIC) { this.dirty.delete(body); continue }
      // Still moving: weigh it once it has settled.
      if (body.velocity.length() > 1.2 || body.angularVelocity.length() > 0.6) continue
      const q = body.quaternion
      if (1 - 2 * (q.x * q.x + q.z * q.z) < 0.985) { this.dirty.delete(body); continue }
      const ids = this.bodyPieces.get(body)!
      if (ids.length < 2) { this.dirty.delete(body); continue }
      const set = new Set(ids)
      const pieces: SupportPiece[] = ids.map((id) => ({ ...this.pieces.get(id)!, ...this.worldPos(id) }))
      if (!pieces.some((p) => p.y - p.sy / 2 < GROUND)) { this.dirty.delete(body); continue }
      let creaking = false
      const inner = this.joints.filter((j) => set.has(j.a) && set.has(j.b))
      const w = weigh(pieces, inner, undefined, onTop.get(body))
      for (const s of w.strains) {
        if (s.ratio <= 1) continue
        const j = s.joint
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
      if (w.unsupported.size) for (const j of inner) if (w.unsupported.has(j.a) !== w.unsupported.has(j.b) && j.health > 0) { j.health = 0; touched.add(j.a); touched.add(j.b); this.overloads++ }
      if (!creaking) this.dirty.delete(body)
    }
    if (touched.size) this.rebuild(touched, new Set(), new Map())
  }

  /** Impacts wear down the joints of the piece that was hit; when they break, the group splits. */
  private wear() {
    if (!this.hits.size) return
    const hits = this.hits, at = this.hitAt
    this.hits = new Map(); this.hitAt = new Map()
    const touched = new Set<number>()
    const shards: number[] = []
    const dmg = new Map<number, number>()
    for (const [id, v] of hits) {
      const p = this.pieces.get(id)
      if (!p) continue
      const m = MATERIALS[materialOf(p)]
      if (v <= m.safeImpact) continue
      if (m.shatters) { shards.push(id); continue }
      dmg.set(id, (v - m.safeImpact) * IMPACT_DAMAGE * m.impactDamage)
      const w = at.get(id)
      if (w && v > m.safeImpact + 1.5) this.emit({ kind: "impact", material: materialOf(p), x: w.x, y: w.y, z: w.z, size: v })
    }
    if (dmg.size) for (const j of this.joints) {
      const d = (dmg.get(j.a) ?? 0) + (dmg.get(j.b) ?? 0)
      if (d > 0) { j.health -= d; if (j.health <= 0) { touched.add(j.a); touched.add(j.b) } }
    }
    if (touched.size) this.rebuild(touched, new Set(), new Map())
    this.shatter(shards)
  }
}
