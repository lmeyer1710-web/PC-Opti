// Where the demolition physics runs: on the page's own thread (simple, and what tests use), or on a thread of its own
// with helper threads weighing buildings, so the physics of a big collapse no longer holds up the picture and the
// processor's other cores share the work. The demo talks to either through the same small surface.

import { Rubble, type PieceTransform, type RubbleEvent } from "./rubble"
import { SPARE, layout } from "./layout"
import type { Piece, Structure } from "./structure"
import { makePool } from "./weigh-pool"

export interface PhysicsWorld {
  /** Pieces still in the world, by id (pieces from a split are added, broken ones removed). */
  readonly pieces: Map<number, Piece>
  /** Which pieces are joined, for fire to creep along. */
  readonly joints: readonly { a: number; b: number }[]
  /** What happened since the drawing last took them (it empties this). */
  events: RubbleEvent[]
  /** Where a piece is now (or, on its own thread, where it is between the last two steps, for smooth motion). */
  transform(id: number): PieceTransform
  /** Non-zero while a piece can't be moving; the same number means it hasn't moved since. */
  stillKey(id: number): number
  stats(): { bodies: number; loose: number; joints: number; largest: number }
  detonate(at: { x: number; y: number; z: number }, power?: number): void
  weaken(ids: Iterable<number>, amount: number): void
  step(dt: number): void
  /** The most threads the physics may use (1: the page's own), and how many are at work now. */
  readonly threads: number
  readonly activeThreads: number
  dispose(): void
}

/** "auto", "main" (no extra threads) or a number of threads for the physics in all. */
export type ThreadSetting = "auto" | "main" | number

/** How many threads a setting means on this machine: physics plus weighing helpers, leaving cores for the page and the graphics driver. */
export function threadsFor(setting: ThreadSetting, cores = typeof navigator === "undefined" ? 1 : navigator.hardwareConcurrency || 1, workers = typeof Worker !== "undefined"): number {
  if (!workers || setting === "main") return 1
  // Auto: every logical core but two (for the page and the graphics driver), with at most 12 helpers' worth.
  if (setting === "auto") return Math.max(2, Math.min(13, cores - 2))
  return Math.max(1, Math.min(16, Math.round(setting)))
}

/** The physics on the page's own thread. */
export class LocalWorld implements PhysicsWorld {
  readonly rubble: Rubble
  readonly threads = 1
  readonly activeThreads = 1
  constructor(structures: Structure[]) { this.rubble = new Rubble(structures, SPARE) }
  get pieces() { return this.rubble.pieces }
  get joints() { return this.rubble.joints }
  get events() { return this.rubble.events }
  set events(e) { this.rubble.events = e }
  transform(id: number) { return this.rubble.transform(id) }
  stillKey(id: number) { return this.rubble.stillKey(id) }
  stats() { return this.rubble.stats() }
  detonate(at: { x: number; y: number; z: number }, power = 1) { this.rubble.detonate(at, power) }
  weaken(ids: Iterable<number>, amount: number) { this.rubble.weaken(ids, amount) }
  step(dt: number) { this.rubble.step(dt) }
  dispose() {}
}

/** Floats per piece in a frame from the physics thread: position, rotation, and the still number (−1: gone). */
export const SLOT = 8

/** One frame back from the physics thread. */
export interface PhysicsFrame {
  kind: "frame"
  buf: ArrayBuffer
  /** How many pieces the buffer holds, in the order the pieces were added. */
  n: number
  events: RubbleEvent[]
  added: Piece[]
  stats: { bodies: number; loose: number; joints: number; largest: number }
}

/** A command from the page to the physics thread. */
export type PhysicsCommand = { kind: "detonate"; at: { x: number; y: number; z: number }; power: number } | { kind: "weaken"; ids: number[]; amount: number }

/** Normalised blend of two rotations (close enough to a true slerp over one frame). */
export function nlerp(a: ArrayLike<number>, ao: number, b: ArrayLike<number>, bo: number, t: number, out: PieceTransform) {
  const flip = a[ao + 3] * b[bo + 3] + a[ao + 4] * b[bo + 4] + a[ao + 5] * b[bo + 5] + a[ao + 6] * b[bo + 6] < 0 ? -1 : 1
  const qx = a[ao + 3] + (b[bo + 3] * flip - a[ao + 3]) * t, qy = a[ao + 4] + (b[bo + 4] * flip - a[ao + 4]) * t
  const qz = a[ao + 5] + (b[bo + 5] * flip - a[ao + 5]) * t, qw = a[ao + 6] + (b[bo + 6] * flip - a[ao + 6]) * t
  const l = Math.hypot(qx, qy, qz, qw) || 1
  out.x = a[ao] + (b[bo] - a[ao]) * t; out.y = a[ao + 1] + (b[bo + 1] - a[ao + 1]) * t; out.z = a[ao + 2] + (b[bo + 2] - a[ao + 2]) * t
  out.qx = qx / l; out.qy = qy / l; out.qz = qz / l; out.qw = qw / l
  return out
}

/**
 * The physics on a thread of its own. Each frame the page sends the time that has passed and any commands, and draws
 * the newest positions it has while the physics works out the next ones at the same time. Only one step is out at a
 * time: if the physics falls behind, the page adds the waiting time to the next step rather than queueing steps.
 * Positions are blended between the last two steps that came back, so pieces move smoothly even when steps come back
 * unevenly.
 */
export class ThreadWorld implements PhysicsWorld {
  readonly pieces = new Map<number, Piece>()
  readonly joints: { a: number; b: number }[] = []
  events: RubbleEvent[] = []
  readonly threads: number
  private worker: Worker
  private helpers: Worker[] = []
  private order: number[] = []
  private slot = new Map<number, number>()
  private prev = new Float32Array(0); private cur = new Float32Array(0)
  private prevAt = 0; private curAt = 0
  private spareBuf: ArrayBuffer | null = null
  private busy = false
  private owed = 0
  private cmds: PhysicsCommand[] = []
  private latest = { bodies: 0, loose: 0, joints: 0, largest: 0 }
  private out: PieceTransform = { x: 0, y: 0, z: 0, qx: 0, qy: 0, qz: 0, qw: 1 }
  private blend = 1
  constructor(detail: number, threads: number) {
    this.threads = threads
    const structures = layout(detail)
    for (const s of structures) { for (const p of s.pieces) this.add(p); for (const j of s.joints) this.joints.push({ a: j.a, b: j.b }) }
    this.cur = this.rest(); this.prev = this.cur.slice()
    this.worker = new Worker(new URL("./physics.worker.ts", import.meta.url), { type: "module" })
    // One weighing helper to start with; the physics thread asks for more when they are all busy, up to `threads` − 1.
    this.maxHelpers = threads - 1
    const first = this.maxHelpers > 0 ? [this.helper()] : []
    this.worker.onmessage = (e: MessageEvent<PhysicsFrame | { kind: "grow" }>) => {
      if (e.data.kind === "grow") { if (this.helpers.length < this.maxHelpers) { const port = this.helper(); this.worker.postMessage({ kind: "port", port }, [port]) } return }
      this.receive(e.data)
    }
    this.worker.postMessage({ kind: "init", detail, ports: first, max: this.maxHelpers }, first)
    this.spareBuf = new Float32Array(this.order.length * SLOT + 4096 * SLOT).buffer
  }
  private maxHelpers: number
  /** Starts a weighing helper and returns a port to it for the physics thread (helpers talk to it directly). */
  private helper(): MessagePort {
    const h = new Worker(new URL("./weigh.worker.ts", import.meta.url), { type: "module" })
    const ch = new MessageChannel()
    h.postMessage({ port: ch.port1 }, [ch.port1])
    this.helpers.push(h)
    return ch.port2
  }
  /** Threads at work now: the physics thread and the helpers it has asked for so far. */
  get activeThreads() { return 1 + this.helpers.length }
  private add(p: Piece) { this.slot.set(p.id, this.order.length); this.order.push(p.id); this.pieces.set(p.id, p) }
  /** Every piece where it was built, before the first step comes back. */
  private rest() {
    const a = new Float32Array(this.order.length * SLOT)
    this.order.forEach((id, i) => { const p = this.pieces.get(id)!; a.set([p.x, p.y, p.z, 0, 0, 0, 1, 0], i * SLOT) })
    return a
  }
  private receive(f: PhysicsFrame) {
    for (const p of f.added) this.add(p)
    const fresh = new Float32Array(f.buf, 0, f.n * SLOT)
    // The oldest frame's buffer goes back to the physics for the step after next.
    this.spareBuf = this.prev.buffer.byteLength >= (this.order.length + 64) * SLOT * 4 ? this.prev.buffer as ArrayBuffer : null
    this.prev = this.cur
    this.cur = fresh
    this.prevAt = this.curAt; this.curAt = performance.now()
    for (let i = 0; i < f.n; i++) if (fresh[i * SLOT + 7] < 0) this.pieces.delete(this.order[i])
    this.events.push(...f.events)
    if (this.events.length > 600) this.events.splice(0, this.events.length - 600)
    this.latest = f.stats
    this.busy = false
    if (this.owed > 0) this.send()
  }
  private send() {
    const buf = this.spareBuf ?? new Float32Array((this.order.length + 4096) * SLOT).buffer
    this.spareBuf = null
    const dt = Math.min(0.1, this.owed)
    this.owed = 0
    this.busy = true
    this.worker.postMessage({ kind: "step", dt, cmds: this.cmds, buf }, [buf])
    this.cmds = []
  }
  step(dt: number) {
    this.owed += dt
    if (!this.busy) this.send()
    // How far the page is between the last two steps that came back: drawing that far along them is smooth, at the
    // cost of showing the physics one step late.
    const gap = this.curAt - this.prevAt
    this.blend = gap > 0 ? Math.min(1, (performance.now() - this.curAt) / gap) : 1
  }
  transform(id: number): PieceTransform {
    const i = this.slot.get(id)
    // One object, filled in place: called thousands of times a frame, and read straight away by every caller.
    if (i === undefined) return this.out
    const o = i * SLOT
    if (o + SLOT > this.cur.length) return this.out
    const still = this.cur[o + 7] > 0
    const t = still || o + SLOT > this.prev.length || this.prev[o + 7] < 0 ? 1 : this.blend
    return nlerp(this.prev.length >= o + SLOT ? this.prev : this.cur, o, this.cur, o, t, this.out)
  }
  stillKey(id: number) {
    const i = this.slot.get(id)
    if (i === undefined || (i + 1) * SLOT > this.cur.length) return 0
    const k = this.cur[i * SLOT + 7]
    // A piece that has just stopped is drawn once more where it came to rest before it counts as still.
    return k > 0 && this.blend >= 1 ? k : 0
  }
  stats() { return this.latest }
  detonate(at: { x: number; y: number; z: number }, power = 1) { this.cmds.push({ kind: "detonate", at: { x: at.x, y: at.y, z: at.z }, power }) }
  weaken(ids: Iterable<number>, amount: number) { this.cmds.push({ kind: "weaken", ids: [...ids], amount }) }
  dispose() { this.worker.terminate(); for (const h of this.helpers) h.terminate() }
}

/** The physics for a detail level and thread setting: on its own threads when it can, else on the page. */
export function makeWorld(detail: number, setting: ThreadSetting, structures = layout(detail)): PhysicsWorld {
  const n = threadsFor(setting)
  if (n <= 1) return new LocalWorld(structures)
  try { return new ThreadWorld(detail, n) } catch { return new LocalWorld(structures) }
}

/** A pool over helper threads reached through ports (used inside the physics thread). */
export const poolOver = makePool
