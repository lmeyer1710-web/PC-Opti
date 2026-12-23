// Traffic lights for the crossings. Each crossing alternates between east-west and north-south; nothing here knows about cars.
// The two directions are never both green: after one turns red, the other waits a second before it goes green.

export const GREEN = 9
export const YELLOW = 2
export const CLEAR = 1
const HALF = GREEN + YELLOW + CLEAR
export const CYCLE = HALF * 2

export type Light = "green" | "yellow" | "red"

/** The light facing traffic that travels along `axis` through the crossing of road `kx` (north-south) and road `ky` (east-west), `t` seconds in. */
export function lightFor(axis: "x" | "y", kx: number, ky: number, t: number): Light {
  // Each crossing starts at its own point in the cycle so a whole street does not change together.
  const u = (((t + kx * 5 + ky * 7) % CYCLE) + CYCLE) % CYCLE
  const own = axis === "x" ? u : (u + HALF) % CYCLE
  return own < GREEN ? "green" : own < GREEN + YELLOW ? "yellow" : "red"
}
