// Helper threads that weigh buildings (support.ts) away from the physics: finding every load path in a big building is
// a few milliseconds each time it changes, and a collapse changes several at once. Jobs go round the helpers in turn.

import type { SupportPiece, SupportResult } from "./support"

/** One building to weigh, as plain data. */
export interface PlainJob {
  pieces: (SupportPiece & { part?: string })[]
  joints: { a: number; b: number; strength: number; health: number }[]
  extra?: [number, number][]
}

export interface WeighPool {
  weigh(jobs: PlainJob[]): Promise<SupportResult[]>
}

/** Anything that can be posted to and answers with messages: a worker, or a port to one. */
interface Port {
  postMessage(m: unknown): void
  addEventListener(type: "message", f: (e: MessageEvent) => void): void
  start?(): void
}

/**
 * A pool over helpers (workers, or ports to them). Each job goes to the helper with the least work waiting. When every
 * helper is busy and there is room for more (`max`), `grow` is asked for another, which arrives through `add`: so a
 * quiet block keeps one helper, and a big collapse spreads over as many cores as the machine can spare.
 */
export function makePool(ports: Port[], grow?: () => void, max = ports.length): WeighPool & { add(p: Port): void; readonly size: number } {
  let ask = 0, asked = false
  const helpers: { port: Port; busy: number }[] = []
  const waiting = new Map<number, { done: (r: SupportResult) => void; h: { busy: number } }>()
  const add = (port: Port) => {
    const h = { port, busy: 0 }
    helpers.push(h)
    asked = false
    port.addEventListener("message", (e: MessageEvent<{ ask: number; result: SupportResult }>) => {
      const w = waiting.get(e.data.ask)
      if (!w) return
      waiting.delete(e.data.ask); w.h.busy--; w.done(e.data.result)
    })
    port.start?.()
  }
  for (const p of ports) add(p)
  return {
    add,
    get size() { return helpers.length },
    weigh(jobs) {
      return Promise.all(jobs.map((job) => new Promise<SupportResult>((done) => {
        let h = helpers[0]
        for (const x of helpers) if (x.busy < h.busy) h = x
        if (h.busy > 0 && helpers.length < max && grow && !asked) { asked = true; grow() }
        const n = ask++
        h.busy++
        waiting.set(n, { done, h })
        h.port.postMessage({ ask: n, job })
      })))
    },
  }
}
