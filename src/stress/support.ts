// Load paths: which pieces carry which. A standing building is a rigid body in the physics, so on its own it would hang
// in the air over a missing column as long as one joint somewhere still held it. This works out, for one connected
// building, how its weight gets down to the ground and how much each joint carries on the way, so a joint asked to carry
// more than it can breaks, and what it held comes down.
//
// The model is simple, and meant to behave sensibly rather than to be engineering:
// - Weight goes down through pieces that stand on each other (columns, piers, walls) at no cost.
// - Where there is nothing underneath, it has to go sideways through slabs and beams to the nearest column. The further
//   it travels sideways, the harder that is on the joints it crosses (a cantilever bends; a short span barely notices).
// - Glass carries nothing but itself.
// - Each joint carries in proportion to its strength, which already depends on the face the pieces share and their
//   materials, and drops as the joint is damaged.
import { MATERIALS, materialOf, type Joint, type Piece } from "./structure"

/** Extra strain per metre a load travels sideways from the column or wall that ends up carrying it. */
export const LEVER = 0.85
/** What a joint carries straight down, and sideways, per unit of strength (scaled again by the material's carry). */
export const CARRY_DOWN = 60
export const CARRY_SIDE = 0.25
/** A piece whose bottom is this close to the ground stands on it. */
export const GROUND = 0.08
/** Cost, in metres of sideways travel, of hanging from the piece above instead of standing on one below. */
const HANG = 0.6

export interface SupportPiece extends Pick<Piece, "id" | "x" | "y" | "z" | "sx" | "sy" | "sz" | "mass" | "kind" | "material" | "anchored"> {}

export interface Strain {
  joint: Joint
  /** True when the weight goes straight down through this joint (compression), false when it goes sideways. */
  down: boolean
  /** Load over capacity: above 1 the joint is overloaded. */
  ratio: number
}

/**
 * `extra` is weight resting on a piece from outside the building (rubble lying on a floor, a wall that has come away
 * and leans on it), by piece id.
 *
 * The strain on every joint of one standing building, given where its pieces are now (upright, so their sizes still
 * line up with the axes). Pieces that don't reach the ground through joints are left out: they are falling, and the
 * physics deals with them.
 */
export function strains(pieces: SupportPiece[], joints: Joint[], grounded: (p: SupportPiece) => boolean = (p) => !!p.anchored || p.y - p.sy / 2 < GROUND): Strain[] {
  return weigh(pieces, joints, grounded).strains
}

export interface Weighing {
  strains: Strain[]
  /** For each piece, how far its weight travels sideways to reach the ground (Infinity: it can't). Glass is left out. */
  reach: Map<number, number>
  /** For each piece, the piece its weight goes to first on the way down (for tracing a load path). */
  via: Map<number, number>
  /** Pieces reaching out further than what holds them out can, or with no way down at all except through glass. */
  unsupported: Set<number>
}

export function weigh(pieces: SupportPiece[], joints: Joint[], grounded: (p: SupportPiece) => boolean = (p) => !!p.anchored || p.y - p.sy / 2 < GROUND, extra?: Map<number, number>): Weighing {
  const index = new Map<number, number>()
  pieces.forEach((p, i) => index.set(p.id, i))
  const n = pieces.length
  const glass = pieces.map((p) => MATERIALS[materialOf(p)].carry < 0.1)
  // Edges: for each piece, (neighbour, joint, kind) where kind is 1 if the neighbour is underneath, -1 if above, 0 beside.
  const adj: { to: number; j: Joint; under: -1 | 0 | 1 }[][] = pieces.map(() => [])
  for (const j of joints) {
    if (j.health <= 0) continue
    const ia = index.get(j.a), ib = index.get(j.b)
    if (ia === undefined || ib === undefined) continue
    const a = pieces[ia], b = pieces[ib]
    const gy = Math.abs(a.y - b.y) - (a.sy + b.sy) / 2
    const stacked = gy > -0.05 && Math.abs(a.x - b.x) < (a.sx + b.sx) / 2 - 0.02 && Math.abs(a.z - b.z) < (a.sz + b.sz) / 2 - 0.02
    const bUnder = stacked ? (b.y < a.y ? 1 : -1) : 0
    adj[ia].push({ to: ib, j, under: bUnder as -1 | 0 | 1 })
    adj[ib].push({ to: ia, j, under: (-bUnder) as -1 | 0 | 1 })
  }

  // How far each piece's weight has to travel to reach something standing on the ground. Each sideways step counts
  // against the reach of the material doing the reaching (a metre of brick uses up far more of what it can do than a
  // metre of steel), so `used` is the share of its reach a path uses up, and above 1 the piece can't be held. `dist`
  // is the plain length of the sideways part of the path, in metres, for the lever below. A shortest path from the
  // ground up, on `used` (Dijkstra on a small binary heap).
  const dist = new Float64Array(n).fill(Infinity)
  const used = new Float64Array(n).fill(Infinity)
  const ground = pieces.map((p) => grounded(p))
  // Entries keep the value they were pushed with, so a piece pushed again nearer doesn't upset the order of the heap.
  const heap: [number, number][] = []
  const less = (a: [number, number], b: [number, number]) => a[0] < b[0] || (a[0] === b[0] && pieces[a[1]].y < pieces[b[1]].y)
  const push = (i: number) => {
    heap.push([used[i], i])
    let k = heap.length - 1
    while (k > 0) { const up = (k - 1) >> 1; if (!less(heap[k], heap[up])) break; [heap[k], heap[up]] = [heap[up], heap[k]]; k = up }
  }
  const pop = () => {
    const top = heap[0], last = heap.pop()!
    if (heap.length) {
      heap[0] = last
      let k = 0
      for (;;) { const l = 2 * k + 1, r = l + 1; let m = k; if (l < heap.length && less(heap[l], heap[m])) m = l; if (r < heap.length && less(heap[r], heap[m])) m = r; if (m === k) break; [heap[k], heap[m]] = [heap[m], heap[k]]; k = m }
    }
    return top[1]
  }
  for (let i = 0; i < n; i++) if (ground[i] && !glass[i]) { dist[i] = 0; used[i] = 0; push(i) }
  const done = new Uint8Array(n)
  const via = new Int32Array(n).fill(-1)
  const span = pieces.map((p) => Math.max(0.01, MATERIALS[materialOf(p)].span))
  while (heap.length) {
    const i = pop()
    if (done[i]) continue
    done[i] = 1
    for (const e of adj[i]) {
      const t = e.to
      if (glass[t] || done[t]) continue
      // From i to t: up onto t (i is under t) is free; hanging t from i costs a little of i's reach; reaching sideways
      // to t costs the distance, out of t's reach.
      const metres = e.under === -1 ? 0 : e.under === 1 ? HANG : Math.hypot(pieces[t].x - pieces[i].x, pieces[t].z - pieces[i].z)
      const u = used[i] + (e.under === -1 ? 0 : e.under === 1 ? metres / span[i] : metres / span[t])
      if (u < used[t]) { used[t] = u; dist[t] = dist[i] + metres; via[t] = i; push(t) }
    }
  }

  // Weight flows from the far end of every path to the ground: each piece hands its own weight, and whatever was handed
  // to it, to the neighbours that are nearer the ground (or level with it and underneath), shared by their strength.
  const order = [...Array(n).keys()].filter((i) => Number.isFinite(dist[i]) && !glass[i]).sort((a, b) => dist[b] - dist[a] || pieces[b].y - pieces[a].y)
  const load = new Float64Array(n)
  const out: Strain[] = []
  const capacity = (e: { to: number; j: Joint; under: number }, i: number) => {
    const m = Math.min(MATERIALS[materialOf(pieces[i])].carry, MATERIALS[materialOf(pieces[e.to])].carry)
    return Math.max(1e-6, e.j.strength * Math.max(0, e.j.health / e.j.strength) * m * (e.under === 1 ? CARRY_DOWN : CARRY_SIDE))
  }
  if (extra) pieces.forEach((p, i) => { load[i] += extra.get(p.id) ?? 0 })
  for (const i of order) {
    load[i] += pieces[i].mass
    if (ground[i]) continue
    const parents = adj[i].filter((e) => !glass[e.to] && Number.isFinite(dist[e.to]) && (dist[e.to] < dist[i] - 1e-9 || (Math.abs(dist[e.to] - dist[i]) <= 1e-9 && e.under === 1)))
    if (!parents.length) continue
    const total = parents.reduce((t, e) => t + e.j.strength * Math.max(0.05, e.j.health / e.j.strength), 0)
    for (const e of parents) {
      const share = (load[i] * e.j.strength * Math.max(0.05, e.j.health / e.j.strength)) / total
      load[e.to] += share
      const lever = 1 + LEVER * dist[i]
      const strain = e.under === 1 ? share : share * lever * lever
      out.push({ joint: e.j, down: e.under === 1, ratio: strain / capacity(e, i) })
    }
  }
  const reach = new Map<number, number>(), unsupported = new Set<number>(), viaId = new Map<number, number>()
  via.forEach((v, i) => { if (v >= 0) viaId.set(pieces[i].id, pieces[v].id) })
  pieces.forEach((p, i) => {
    if (glass[i]) return
    reach.set(p.id, dist[i])
    if (!(used[i] <= 1)) unsupported.add(p.id)
  })
  return { strains: out, reach, unsupported, via: viaId }
}

/** How much of a joint's strength holds when it is pulled apart rather than pressed, by material (the weaker counts). */
export const TENSION: Record<ReturnType<typeof materialOf>, number> = { wood: 0.5, stone: 0.08, brick: 0.06, concrete: 0.3, glass: 0, steel: 1.5 }
/** Scales how much turning a part's joints to the rest of its building can resist before they tear. */
export const TIP = 0.15

export interface Overturn {
  part: string
  /** Turning from the part's weight leaning past its footing, over what the joints to the rest can hold: above 1 it tips. */
  ratio: number
  /** The joints between the part and the rest of the building, which tear when it tips. */
  cut: Joint[]
}

/**
 * Parts of a building (a bell tower against a church) stand on their own footing. When what is left under a part no
 * longer reaches out as far as its centre of weight, its weight turns it outwards about the edge of that footing, and
 * only the joints that tie it to the rest of the building hold it back, pulled apart (where masonry is weak) with a
 * lever as long as their height above the footing. Rigid bodies can't feel that by themselves: the tower and the
 * church are one body, whose weight is still well inside the church's walls.
 */
export function overturning(pieces: (SupportPiece & { part?: string })[], joints: Joint[], grounded: (p: SupportPiece) => boolean = (p) => !!p.anchored || p.y - p.sy / 2 < GROUND): Overturn[] {
  const parts = new Map<string, number[]>()
  pieces.forEach((p, i) => { if (p.part) { const l = parts.get(p.part); if (l) l.push(i); else parts.set(p.part, [i]) } })
  if (!parts.size || [...parts.values()].reduce((n, l) => n + l.length, 0) === pieces.length && parts.size < 2) return []
  const index = new Map<number, number>()
  pieces.forEach((p, i) => index.set(p.id, i))
  const out: Overturn[] = []
  for (const [part, members] of parts) {
    const inPart = new Set(members.map((i) => pieces[i].id))
    let M = 0, cx = 0, cz = 0
    for (const i of members) { const p = pieces[i]; M += p.mass; cx += p.x * p.mass; cz += p.z * p.mass }
    if (M <= 0) continue
    cx /= M; cz /= M
    // The footing: pieces of the part on the ground, or standing on something that isn't the part.
    let x0 = Infinity, x1 = -Infinity, z0 = Infinity, z1 = -Infinity, base = Infinity
    const foot = (p: SupportPiece) => { x0 = Math.min(x0, p.x - p.sx / 2); x1 = Math.max(x1, p.x + p.sx / 2); z0 = Math.min(z0, p.z - p.sz / 2); z1 = Math.max(z1, p.z + p.sz / 2); base = Math.min(base, p.y - p.sy / 2) }
    const cut: Joint[] = []
    for (const i of members) if (grounded(pieces[i])) foot(pieces[i])
    for (const j of joints) {
      if (j.health <= 0 || inPart.has(j.a) === inPart.has(j.b)) continue
      const ia = index.get(j.a), ib = index.get(j.b)
      if (ia === undefined || ib === undefined) continue
      cut.push(j)
      const [mine, other] = inPart.has(j.a) ? [pieces[ia], pieces[ib]] : [pieces[ib], pieces[ia]]
      const onTop = Math.abs(mine.y - mine.sy / 2 - (other.y + other.sy / 2)) < 0.05 && Math.abs(mine.x - other.x) < (mine.sx + other.sx) / 2 - 0.02 && Math.abs(mine.z - other.z) < (mine.sz + other.sz) / 2 - 0.02
      if (onTop) foot(mine)
    }
    if (!cut.length || !Number.isFinite(base)) continue
    const lean = Math.hypot(Math.max(0, x0 - cx, cx - x1), Math.max(0, z0 - cz, cz - z1)) - 0.05
    if (lean <= 0) { out.push({ part, ratio: 0, cut }); continue }
    let hold = 0
    for (const j of cut) {
      const a = pieces[index.get(j.a)!], b = pieces[index.get(j.b)!]
      const m = Math.min(TENSION[materialOf(a)], TENSION[materialOf(b)])
      hold += Math.max(0, j.health) * m * Math.max(0.3, (a.y + b.y) / 2 - base)
    }
    out.push({ part, ratio: (M * lean) / Math.max(1e-6, hold * TIP), cut })
  }
  return out
}

/** One building to weigh, as it stood when it was sent off. */
export interface SupportJob<B = unknown> {
  body: B
  ids: number[]
  pieces: (SupportPiece & { part?: string })[]
  joints: Joint[]
  extra?: Map<number, number>
}

/** How a building was weighed, with joints given by their place in the job's list (so it can cross to another thread). */
export interface SupportResult {
  strains: { joint: number; ratio: number }[]
  unsupported: number[]
  overturn: { ratio: number; cut: number[] }[]
}

/** The part of a piece the weighing reads, as plain data to send to a helper thread. */
export const plainPiece = (p: SupportPiece & { part?: string }): SupportPiece & { part?: string } =>
  ({ id: p.id, x: p.x, y: p.y, z: p.z, sx: p.sx, sy: p.sy, sz: p.sz, mass: p.mass, kind: p.kind, material: p.material, anchored: p.anchored, part: p.part })

/** Weighs one building and its parts' footing: the work a helper thread does. */
export function weighJob(pieces: (SupportPiece & { part?: string })[], joints: Joint[], extra?: Map<number, number> | [number, number][]): SupportResult {
  const at = new Map<Joint, number>()
  joints.forEach((j, i) => at.set(j, i))
  const w = weigh(pieces, joints, undefined, extra instanceof Map || extra === undefined ? extra : new Map(extra))
  return {
    strains: w.strains.map((s) => ({ joint: at.get(s.joint)!, ratio: s.ratio })),
    unsupported: [...w.unsupported],
    overturn: overturning(pieces, joints).map((o) => ({ ratio: o.ratio, cut: o.cut.map((j) => at.get(j)!) })),
  }
}
