// The demolition physics on a thread of its own (see physics-host.ts): it builds the same block as the page, steps it
// when asked, and sends back where every piece is, what happened, and any pieces that breaking up added.

import { SLOT, type PhysicsCommand } from "./physics-host"
import { SPARE, layout } from "./layout"
import { Rubble } from "./rubble"
import type { Piece } from "./structure"
import { makePool } from "./weigh-pool"

let rubble: Rubble | null = null
let pool: ReturnType<typeof makePool> | null = null
const order: number[] = []

self.onmessage = (e: MessageEvent) => {
  const m = e.data
  if (m.kind === "init") {
    const structures = layout(m.detail as number)
    rubble = new Rubble(structures, SPARE)
    order.length = 0
    for (const s of structures) for (const p of s.pieces) order.push(p.id)
    const ports = m.ports as MessagePort[]
    // Helpers are added as the work needs them: the page makes one more each time it's asked, up to `max`.
    pool = ports.length ? makePool(ports, () => (self as unknown as Worker).postMessage({ kind: "grow" }), m.max as number) : null
    rubble.pool = pool
    return
  }
  if (m.kind === "port") { pool?.add(m.port as MessagePort); return }
  if (m.kind !== "step" || !rubble) return
  for (const c of m.cmds as PhysicsCommand[]) {
    if (c.kind === "detonate") rubble.detonate(c.at, c.power)
    else rubble.weaken(c.ids, c.amount)
  }
  rubble.step(m.dt as number)
  const events = rubble.events.splice(0)
  const added: Piece[] = []
  for (const ev of events) if (ev.kind === "split") for (const id of ev.children ?? []) { const p = rubble.pieces.get(id); if (p) { added.push(p); order.push(id) } }
  let f = new Float32Array(m.buf as ArrayBuffer)
  if (f.length < order.length * SLOT) f = new Float32Array((order.length + 4096) * SLOT)
  for (let i = 0; i < order.length; i++) {
    const id = order[i], o = i * SLOT
    if (!rubble.pieces.has(id)) { f[o + 7] = -1; continue }
    const t = rubble.transform(id)
    f[o] = t.x; f[o + 1] = t.y; f[o + 2] = t.z; f[o + 3] = t.qx; f[o + 4] = t.qy; f[o + 5] = t.qz; f[o + 6] = t.qw
    f[o + 7] = rubble.stillKey(id)
  }
  ;(self as unknown as Worker).postMessage({ kind: "frame", buf: f.buffer, n: order.length, events, added, stats: rubble.stats(), helpers: pool?.size ?? 0 }, [f.buffer])
}
