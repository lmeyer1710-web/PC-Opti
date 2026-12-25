// One weighing helper: takes buildings to weigh and sends back how they were weighed (see weigh-pool.ts). It may be
// reached through a port (from the physics thread) as well as directly.

import { weighJob } from "./support"
import type { PlainJob } from "./weigh-pool"

const answer = (port: { postMessage(m: unknown): void }) => (e: MessageEvent<{ ask: number; job: PlainJob }>) => {
  const { ask, job } = e.data
  port.postMessage({ ask, result: weighJob(job.pieces, job.joints.map((j) => ({ ...j })), job.extra) })
}

self.addEventListener("message", (e: MessageEvent) => {
  // A port handed over by the page: answer whoever is at the other end of it.
  if (e.data?.port) { const port = e.data.port as MessagePort; port.onmessage = answer(port); return }
  answer(self as unknown as { postMessage(m: unknown): void })(e)
})
