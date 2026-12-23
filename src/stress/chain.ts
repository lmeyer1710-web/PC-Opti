// Chain reactions: a charge close to a blast is caught in it and goes off a moment later.

/** How near, in metres, a charge must be to a blast to be set off by it. */
export const CHAIN_RADIUS = 5

/** Indexes of the charges within reach of a blast at `at`. */
export function caught(at: { x: number; y: number; z: number }, charges: { x: number; y: number; z: number }[]): number[] {
  const out: number[] = []
  charges.forEach((c, i) => { if (Math.hypot(c.x - at.x, c.y - at.y, c.z - at.z) < CHAIN_RADIUS) out.push(i) })
  return out
}
