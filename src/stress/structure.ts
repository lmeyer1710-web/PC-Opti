// The things to knock down: buildings made of planks, posts and beams that touch each other. Where two pieces touch there
// is a joint with a strength. A blast wears joints down by how close it is, and pieces right next to it are destroyed.
// This file only describes shapes and damage; rubble.ts makes them move.

export type PieceKind = "post" | "board" | "beam" | "block"

/**
 * What a piece is made of. The material decides how heavy it is, how strong its joints are, how hard a knock it takes
 * before it starts to break, and how it fails: glass shatters at the first real knock, brick crumbles brick by brick,
 * concrete holds a lot and then snaps in big slabs, wood splinters and sags first, steel bends a long way before it gives.
 */
export type Material = "wood" | "stone" | "brick" | "concrete" | "glass" | "steel"

export interface MaterialProps {
  /** Weight per cubic metre, in the same units as the old plank densities (wood 0.55 to 0.7). */
  density: number
  /** Multiplies a joint's strength. A joint between two materials takes the weaker one. */
  joint: number
  /** Impact speed (m/s) below which a knock does it no harm. */
  safeImpact: number
  /** How much damage a hard knock does, relative to wood. */
  impactDamage: number
  /** Multiplies how far a blast reaches into it: glass is blown out well beyond the charge, steel only right next to it. */
  blastReach: number
  /** How much weight a joint can carry, relative to its strength (see support.ts). */
  carry: number
  /** Brittle materials fail all at once when overloaded; tough ones wear down over a few seconds first (sag and creak). */
  brittle: boolean
  /** Breaks into shards rather than coming loose in one piece. */
  shatters: boolean
  /** How far, in metres, it can reach out sideways from the column or wall under it before it can't hold itself up. */
  span: number
}

export const MATERIALS: Record<Material, MaterialProps> = {
  wood: { span: 5.5, density: 0.6, joint: 1, safeImpact: 3, impactDamage: 1, blastReach: 1, carry: 1, brittle: false, shatters: false },
  stone: { span: 1.5, density: 2.4, joint: 1, safeImpact: 3, impactDamage: 1, blastReach: 1, carry: 1.6, brittle: true, shatters: false },
  brick: { span: 1.5, density: 1.9, joint: 0.55, safeImpact: 2.2, impactDamage: 1.8, blastReach: 1.15, carry: 1.3, brittle: true, shatters: false },
  concrete: { span: 3.2, density: 2.4, joint: 2.6, safeImpact: 3.5, impactDamage: 0.9, blastReach: 0.9, carry: 1.0, brittle: true, shatters: false },
  glass: { span: 0, density: 2.5, joint: 0.2, safeImpact: 1.2, impactDamage: 5, blastReach: 2.6, carry: 0.05, brittle: true, shatters: true },
  steel: { span: 6, density: 4.5, joint: 6, safeImpact: 8, impactDamage: 0.25, blastReach: 0.8, carry: 2, brittle: false, shatters: false },
}

/** Wood for planks, posts and beams; stone for blocks, unless a builder says otherwise. */
export const materialOf = (p: Pick<Piece, "kind" | "material">): Material => p.material ?? (p.kind === "block" ? "stone" : "wood")

export interface Piece {
  id: number
  kind: PieceKind
  /** Centre of the piece and its size, in world units, before anything moves. */
  x: number; y: number; z: number
  sx: number; sy: number; sz: number
  mass: number
  /** Bolted into the ground: never moves, whatever happens to what stands on it. Only a blast can remove it. */
  anchored?: boolean
  /** Left out for the old timber buildings: see materialOf. */
  material?: Material
  /** A colour to paint it, in place of its material's own (a sign, say). */
  paint?: number
  /** A column, pier or wall that carries the floors above it. Only used to point them out (and by tests). */
  bearing?: boolean
  /**
   * Which part of the building it belongs to, where a building is made of parts that stand on their own footing (a
   * bell tower against a church, a mast on a roof). A part whose weight leans out past what is left under it pulls
   * away from the rest and tips over, unless what joins it to the rest is strong enough to hold it.
   */
  part?: string
}

export interface Joint {
  a: number
  b: number
  /** What it takes to break it. */
  strength: number
  /** Starts at the strength and wears down; the joint breaks at zero. */
  health: number
}

export interface Structure {
  name: string
  /** For the big buildings: a name to show and where its footprint is, so the camera and scripts can find it. */
  label?: string
  pieces: Piece[]
  joints: Joint[]
}

export interface Vec { x: number; y: number; z: number }

const DENSITY: Record<PieceKind, number> = { post: 0.7, board: 0.55, beam: 0.7, block: 2.4 }

export class Builder {
  pieces: Piece[] = []
  /** The material new pieces get; undefined keeps the old timber-and-stone defaults. */
  material: Material | undefined
  /** Marks new pieces as load-bearing while set. */
  bearing = false
  /** The part new pieces belong to, while set (see Piece.part). */
  part: string | undefined
  constructor(private origin: { x: number; z: number }, readonly detail: number, private idBase: number) {}

  /** Adds a box from its low corner. */
  box(kind: PieceKind, x: number, y: number, z: number, sx: number, sy: number, sz: number, density?: number, anchored = false) {
    const material = this.material
    const mass = sx * sy * sz * (density ?? (material ? MATERIALS[material].density : DENSITY[kind]))
    const p: Piece = { id: this.idBase + this.pieces.length, kind, x: this.origin.x + x + sx / 2, y: y + sy / 2, z: this.origin.z + z + sz / 2, sx, sy, sz, mass, anchored }
    if (material) p.material = material
    if (this.bearing) p.bearing = true
    if (this.part) p.part = this.part
    this.pieces.push(p)
  }

  /** Runs `f` with pieces made of `m` (and load-bearing if `bearing`). */
  with(m: Material, f: () => void, bearing = false) {
    const was = this.material, wasB = this.bearing
    this.material = m; this.bearing = bearing
    f()
    this.material = was; this.bearing = wasB
  }

  /** A run of boards along x or z, cut into `detail` parts along its length. */
  run(kind: PieceKind, x: number, y: number, z: number, length: number, sy: number, sz: number, alongX: boolean) {
    const parts = this.detail
    const len = length / parts
    for (let i = 0; i < parts; i++) {
      if (alongX) this.box(kind, x + i * len, y, z, len, sy, sz)
      else this.box(kind, x, y, z + i * len, sz, sy, len)
    }
  }

  finish(name: string, label?: string): Structure {
    const st: Structure = { name, pieces: this.pieces, joints: connect(this.pieces) }
    if (label) st.label = label
    return st
  }
}

const TOUCH = 0.03

/** A joint wherever two pieces touch face to face; stronger the more face they share. */
export function connect(pieces: Piece[]): Joint[] {
  const joints: Joint[] = []
  // A grid of 2 m cells, so a building of thousands of pieces only compares neighbours.
  const CELL = 2, grid = new Map<string, number[]>()
  const key = (x: number, y: number, z: number) => `${x},${y},${z}`
  const span = (c: number, s: number) => [Math.floor((c - s / 2 - TOUCH) / CELL), Math.floor((c + s / 2 + TOUCH) / CELL)]
  pieces.forEach((p, i) => {
    const [x0, x1] = span(p.x, p.sx), [y0, y1] = span(p.y, p.sy), [z0, z1] = span(p.z, p.sz)
    for (let x = x0; x <= x1; x++) for (let y = y0; y <= y1; y++) for (let z = z0; z <= z1; z++) { const k = key(x, y, z); const g = grid.get(k); if (g) g.push(i); else grid.set(k, [i]) }
  })
  const pairs = new Set<number>()
  for (const g of grid.values()) for (let u = 0; u < g.length; u++) for (let v = u + 1; v < g.length; v++) {
    const i = Math.min(g[u], g[v]), j = Math.max(g[u], g[v])
    pairs.add(i * pieces.length + j)
  }
  for (const pair of [...pairs].sort((m, n) => m - n)) {
    const i = Math.floor(pair / pieces.length), j = pair % pieces.length
    const a = pieces[i], b = pieces[j]
    const gx = Math.abs(a.x - b.x) - (a.sx + b.sx) / 2, gy = Math.abs(a.y - b.y) - (a.sy + b.sy) / 2, gz = Math.abs(a.z - b.z) - (a.sz + b.sz) / 2
    if (gx > TOUCH || gy > TOUCH || gz > TOUCH) continue
    const ox = Math.min(a.x + a.sx / 2, b.x + b.sx / 2) - Math.max(a.x - a.sx / 2, b.x - b.sx / 2)
    const oy = Math.min(a.y + a.sy / 2, b.y + b.sy / 2) - Math.max(a.y - a.sy / 2, b.y - b.sy / 2)
    const oz = Math.min(a.z + a.sz / 2, b.z + b.sz / 2) - Math.max(a.z - a.sz / 2, b.z - b.sz / 2)
    // The face they share is the two overlaps that are positive; the third is about zero.
    const face = [ox, oy, oz].filter((v) => v > TOUCH).reduce((t, v) => t * v, 1)
    if ([ox, oy, oz].filter((v) => v > TOUCH).length < 2) continue
    const strength = (14 + 55 * Math.min(face, 0.8)) * Math.min(MATERIALS[materialOf(a)].joint, MATERIALS[materialOf(b)].joint)
    joints.push({ a: a.id, b: b.id, strength, health: strength })
  }
  return joints
}

/** Groups of pieces that are still held together by joints, given the ones that are left. */
export function components(ids: number[], joints: Joint[]): number[][] {
  const parent = new Map<number, number>()
  for (const id of ids) parent.set(id, id)
  const find = (x: number): number => { let r = x; while (parent.get(r) !== r) r = parent.get(r)!; while (parent.get(x) !== r) { const n = parent.get(x)!; parent.set(x, r); x = n } return r }
  for (const j of joints) if (parent.has(j.a) && parent.has(j.b)) parent.set(find(j.a), find(j.b))
  const groups = new Map<number, number[]>()
  for (const id of ids) { const r = find(id); const g = groups.get(r); if (g) g.push(id); else groups.set(r, [id]) }
  return [...groups.values()]
}

/** Reach of a charge's effect on pieces, in world units, for power 1. */
export const DESTROY_RADIUS = 1.3
export const JOINT_RADIUS = 3.2

export interface BlastResult {
  destroyed: number[]
  brokenJoints: number
  /** The push each piece within reach got, as a velocity change, to apply once it is free. */
  impulses: Map<number, Vec>
}

/**
 * A charge going off at `at`. Pieces whose middle is within the destroy radius are blown loose. Joints within reach are
 * worn down by 1/(1+d²) of the charge's strength, so several charges near the same spot do what one cannot.
 * Joints of destroyed pieces are removed by the caller.
 */
export function blast(s: Structure, at: Vec, power: number): BlastResult {
  const byId = new Map(s.pieces.map((p) => [p.id, p]))
  const destroyed: number[] = []
  const impulses = new Map<number, Vec>()
  const radius = DESTROY_RADIUS * Math.cbrt(power)
  for (const p of s.pieces) {
    const dx = p.x - at.x, dy = p.y - at.y, dz = p.z - at.z
    const d = Math.hypot(dx, dy, dz)
    if (d < JOINT_RADIUS * 1.4) {
      const k = (16 * power) / (1 + d * d) / Math.sqrt(Math.max(p.mass, 0.2))
      const n = d < 1e-6 ? { x: 0, y: 1, z: 0 } : { x: dx / d, y: dy / d + 0.25, z: dz / d }
      impulses.set(p.id, { x: n.x * k, y: n.y * k, z: n.z * k })
    }
    if (d < radius * MATERIALS[materialOf(p)].blastReach) destroyed.push(p.id)
  }
  let broken = 0
  for (const j of s.joints) {
    if (j.health <= 0) continue
    const a = byId.get(j.a)!, b = byId.get(j.b)!
    const d = Math.hypot((a.x + b.x) / 2 - at.x, (a.y + b.y) / 2 - at.y, (a.z + b.z) / 2 - at.z)
    if (d > JOINT_RADIUS * Math.cbrt(power)) continue
    j.health -= (190 * power) / (1 + d * d)
    if (j.health <= 0) broken++
  }
  return { destroyed, brokenJoints: broken, impulses }
}

// ---------------------------------------------------------------- the buildings

type At = { x: number; z: number }

/** A five-storey timber tower: four posts a storey, boarded walls, a board floor between each storey. */
export function buildTower(at: At, detail: number, idBase = 0): Structure {
  const b = new Builder(at, detail, idBase)
  const W = 4, H = 3, T = 0.4, N = 5
  for (let s = 0; s < N; s++) {
    const y0 = s * (H + T)
    for (const [px, pz] of [[0, 0], [W - 0.6, 0], [0, W - 0.6], [W - 0.6, W - 0.6]]) b.box("post", px - W / 2, y0, pz - W / 2, 0.6, H, 0.6)
    // Four boards high on each wall, between the posts.
    for (let r = 0; r < 4; r++) {
      const yy = y0 + r * (H / 4), hh = H / 4
      b.run("board", 0.6 - W / 2, yy, -W / 2 + 0.15, W - 1.2, hh, 0.3, true)
      b.run("board", 0.6 - W / 2, yy, W / 2 - 0.45, W - 1.2, hh, 0.3, true)
      b.run("board", -W / 2 + 0.15, yy, 0.6 - W / 2, W - 1.2, hh, 0.3, false)
      b.run("board", W / 2 - 0.45, yy, 0.6 - W / 2, W - 1.2, hh, 0.3, false)
    }
    // The floor above, four boards across.
    for (let f = 0; f < 4; f++) b.run("board", -W / 2, y0 + H, -W / 2 + f * (W / 4), W, T, W / 4, true)
  }
  return b.finish("tower")
}

/** A two-storey house, longer than it is wide. */
export function buildHouse(at: At, detail: number, idBase = 1000): Structure {
  const b = new Builder(at, detail, idBase)
  const L = 7, W = 5, H = 2.8, T = 0.35
  for (let s = 0; s < 2; s++) {
    const y0 = s * (H + T)
    for (const [px, pz] of [[0, 0], [L - 0.5, 0], [0, W - 0.5], [L - 0.5, W - 0.5], [(L - 0.5) / 2, 0], [(L - 0.5) / 2, W - 0.5]]) b.box("post", px - L / 2, y0, pz - W / 2, 0.5, H, 0.5)
    for (let r = 0; r < 3; r++) {
      const yy = y0 + r * (H / 3), hh = H / 3
      b.run("board", -L / 2 + 0.5, yy, -W / 2 + 0.1, (L - 1) / 2 - 0.25, hh, 0.3, true)
      b.run("board", 0.25, yy, -W / 2 + 0.1, (L - 1) / 2 - 0.25, hh, 0.3, true)
      b.run("board", -L / 2 + 0.5, yy, W / 2 - 0.4, (L - 1) / 2 - 0.25, hh, 0.3, true)
      b.run("board", 0.25, yy, W / 2 - 0.4, (L - 1) / 2 - 0.25, hh, 0.3, true)
      b.run("board", -L / 2 + 0.1, yy, -W / 2 + 0.5, W - 1, hh, 0.3, false)
      b.run("board", L / 2 - 0.4, yy, -W / 2 + 0.5, W - 1, hh, 0.3, false)
    }
    for (let f = 0; f < 5; f++) b.run("board", -L / 2, y0 + H, -W / 2 + f * (W / 5), L, T, W / 5, true)
  }
  // A stepped gable: three boards along the house, each narrower than the one below, up to a ridge.
  const roofY = 2 * (H + T)
  for (let k = 0; k < 3; k++) {
    const w = W * (0.9 - 0.3 * k)
    b.run("board", -L / 2, roofY + k * 0.4, -w / 2, L, 0.4, w, true)
  }
  return b.finish("house")
}

/** A footbridge: two stacked-block pylons and a deck of boards over the gap. */
export function buildBridge(at: At, detail: number, idBase = 2000): Structure {
  const b = new Builder(at, detail, idBase)
  const gap = 9, pw = 1.6
  for (const px of [-gap / 2 - pw, gap / 2]) for (let k = 0; k < 4; k++) b.box("block", px, k * 1.2, -1.2, pw, 1.2, 2.4)
  // Two steel girders from pylon to pylon carry the deck, so the long span holds however finely the boards are cut.
  b.with("steel", () => { for (const z of [-1.2, 0.8]) b.run("beam", -gap / 2 - pw, 4.8, z, gap + 2 * pw, 0.4, 0.4, true) })
  for (let d = 0; d < 3; d++) b.run("board", -gap / 2 - pw, 5.2, -1.2 + d * 0.8, gap + 2 * pw, 0.4, 0.8, true)
  b.with("steel", () => { for (const z of [-1.2, 1.0]) b.run("beam", -gap / 2 - pw, 5.6, z, gap + 2 * pw, 0.25, 0.2, true) })
  return b.finish("bridge")
}

/** A water tank on four stilts with cross bracing. */
export function buildTank(at: At, detail: number, idBase = 3000): Structure {
  const b = new Builder(at, detail, idBase)
  const W = 3.2, H = 6
  for (const [px, pz] of [[0, 0], [W - 0.4, 0], [0, W - 0.4], [W - 0.4, W - 0.4]]) b.box("post", px - W / 2, 0, pz - W / 2, 0.4, H, 0.4)
  b.run("beam", -W / 2 + 0.4, 2.4, -W / 2, W - 0.8, 0.3, 0.4, true); b.run("beam", -W / 2 + 0.4, 2.4, W / 2 - 0.4, W - 0.8, 0.3, 0.4, true)
  b.run("beam", -W / 2, 2.4, -W / 2 + 0.4, W - 0.8, 0.3, 0.4, false)
  b.box("board", -W / 2 - 0.2, H, -W / 2 - 0.2, W + 0.4, 0.4, W + 0.4)
  b.box("block", -W / 2, H + 0.4, -W / 2, W, 2.6, W, 0.9)
  return b.finish("tank")
}

/** A three-level scaffold: posts, decks and cross-braces, the kind that goes up the side of a building. */
export function buildScaffold(at: At, detail: number, idBase = 5000): Structure {
  const b = new Builder(at, detail, idBase)
  const L = 6, D = 1.6
  for (let i = 0; i <= 3; i++) for (const z of [-D / 2, D / 2 - 0.25]) b.box("post", -L / 2 + i * ((L - 0.25) / 3), 0, z, 0.25, 6.2, 0.25)
  for (let lv = 1; lv <= 3; lv++) { b.box("board", -L / 2, lv * 2 - 0.2, -D / 2, L, 0.2, D); }
  for (const z of [-D / 2, D / 2 - 0.1]) { b.run("beam", -L / 2 + 0.25, 1, z, L - 0.5, 0.15, 0.1, true); b.run("beam", -L / 2 + 0.25, 3, z, L - 0.5, 0.15, 0.1, true) }
  return b.finish("scaffold")
}

/** A freestanding brick wall, a few courses high. */
export function buildWall(at: At, detail: number, idBase = 6000): Structure {
  const b = new Builder(at, detail, idBase)
  for (let c = 0; c < 6; c++) for (let i = 0; i < 6; i++) b.box("block", -4.8 + i * 1.6 + (c % 2) * 0.8 - (c % 2 && i === 5 ? 0.8 : 0), c * 0.6, -0.3, c % 2 && i === 5 ? 0.8 : 1.6, 0.6, 0.6, 0.9)
  return b.finish("wall")
}

/** Stacked crates: a pyramid of boxes that goes over in pieces. */
export function buildCrates(at: At, detail: number, idBase = 7000): Structure {
  const b = new Builder(at, detail, idBase)
  for (let r = 0; r < 4; r++) for (let i = 0; i < 4 - r; i++) b.box("board", -2 + r * 0.55 + i * 1.1, r * 1.1, -0.55, 1.1, 1.1, 1.1)
  return b.finish("crates")
}

/** A picket fence: posts and two rails. */
export function buildFence(at: At, detail: number, idBase = 8000): Structure {
  const b = new Builder(at, detail, idBase)
  for (let i = 0; i < 8; i++) b.box("post", -5.6 + i * 1.6, 0, -0.1, 0.25, 1.4, 0.25)
  b.run("beam", -5.6, 0.35, 0.15, 11.4, 0.18, 0.1, true); b.run("beam", -5.6, 0.95, 0.15, 11.4, 0.18, 0.1, true)
  return b.finish("fence")
}

/**
 * A tower crane: a wide foundation of blocks bolted into the ground, a tall mast, a jib out to one side and a counterweight on the other, weighted so
 * that the whole crane balances over the middle of its base, like a real one.
 */
export function buildCrane(at: At, detail: number, idBase = 4000): Structure {
  const b = new Builder(at, detail, idBase)
  const BASE = 5.4, M = 3, H = 16
  for (let i = 0; i < 3; i++) for (let j = 0; j < 3; j++) b.box("block", -BASE / 2 + i * (BASE / 3), 0, -BASE / 2 + j * (BASE / 3), BASE / 3, 0.9, BASE / 3, undefined, true)
  for (let s = 0; s < H / 2; s++) {
    const y0 = 0.9 + s * 2
    for (const [px, pz] of [[0, 0], [M - 0.3, 0], [0, M - 0.3], [M - 0.3, M - 0.3]]) b.box("post", px - M / 2, y0, pz - M / 2, 0.3, 2, 0.3)
    b.box("beam", -M / 2 + 0.3, y0 + 0.85, -M / 2, M - 0.6, 0.25, 0.3); b.box("beam", -M / 2 + 0.3, y0 + 0.85, M / 2 - 0.3, M - 0.6, 0.25, 0.3)
  }
  const top = 0.9 + H
  b.box("board", -M / 2 - 0.4, top, -M / 2 - 0.4, M + 0.8, 0.5, M + 0.8)
  b.run("beam", -M / 2, top + 0.5, -0.2, 11, 0.4, 0.4, true)
  b.run("beam", -M / 2 - 3, top + 0.5, -0.2, 3, 0.4, 0.4, true)
  b.box("board", -0.4, top + 0.9, -0.5, 1, 1, 1)
  // Size the counterweight so the centre of mass of the whole crane is over the middle of the base.
  const moment = b.pieces.reduce((t, p) => t + p.mass * (p.x - at.x), 0)
  const cwX = -M / 2 - 3 + 0.8
  const cwMass = Math.max(0.5, -moment / cwX)
  b.box("block", cwX - 0.8, top + 0.9, -0.5, 1.6, 1.4, 1, cwMass / (1.6 * 1.4 * 1))
  return b.finish("crane")
}

/** Share of a building's original height that must still be up for it to count as standing. */
export const STANDING_RATIO = 0.6

/** Is a building still standing? `topOf` gives where a piece's top is now, or null if the piece was removed. A building stands while
 *  its highest remaining piece is at least `STANDING_RATIO` of its original height. */
export function standing(s: Structure, topOf: (id: number) => number | null): boolean {
  const original = Math.max(...s.pieces.map((p) => p.y + p.sy / 2))
  let now = -Infinity
  for (const p of s.pieces) { const t = topOf(p.id); if (t !== null && t > now) now = t }
  return now >= original * STANDING_RATIO
}
