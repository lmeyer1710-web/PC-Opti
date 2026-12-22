// People strolling round the sidewalk of their block. They never leave it, which keeps them clear of the cars.
import { BLOCKS, PERIOD, rng, ROAD, type City } from "./city"

export interface Person {
  id: number
  x: number
  y: number
  /** Direction of travel in radians, 0 east and growing towards south. */
  angle: number
  speed: number
  /** Which of the clothing colours, 0 to TONES - 1. */
  tone: number
  lot: number
  /** Distance travelled along the lot's sidewalk ring, in cells. */
  s: number
  way: 1 | -1
}

export const TONES = 6
const SIDE = PERIOD - ROAD - 0 // outer side of the ring in cells: 12
const RING = 4 * (SIDE - 1)

/** The middle of the ring cell that is `s` cells round the lot, going clockwise from its top left corner. */
function ringPoint(lot: number, s: number): { x: number; y: number } {
  const bx = lot % BLOCKS, by = Math.floor(lot / BLOCKS)
  const x0 = bx * PERIOD + ROAD, y0 = by * PERIOD + ROAD
  const n = SIDE - 1
  const t = ((s % RING) + RING) % RING
  let dx: number, dy: number
  if (t < n) { dx = t; dy = 0 } else if (t < 2 * n) { dx = n; dy = t - n } else if (t < 3 * n) { dx = n - (t - 2 * n); dy = n } else { dx = 0; dy = n - (t - 3 * n) }
  return { x: x0 + dx + 0.5, y: y0 + dy + 0.5 }
}

export class Pedestrians {
  people: Person[] = []

  constructor(_city: City, count: number, seed: number) {
    const rand = rng(seed * 104729 + 7)
    for (let i = 0; i < count; i++) {
      const lot = Math.floor(rand() * BLOCKS * BLOCKS)
      const s = rand() * RING
      const p = ringPoint(lot, s)
      this.people.push({ id: i + 1, x: p.x, y: p.y, angle: 0, speed: 1.1 + rand() * 1.1, tone: Math.floor(rand() * TONES), lot, s, way: rand() < 0.5 ? 1 : -1 })
      this.face(this.people[i])
    }
  }

  private face(a: Person) {
    const ahead = ringPoint(a.lot, a.s + a.way * 0.3)
    a.angle = Math.atan2(ahead.y - a.y, ahead.x - a.x)
  }

  step(dt: number) {
    for (const a of this.people) {
      a.s += a.way * a.speed * dt
      const p = ringPoint(a.lot, a.s)
      // Round a corner the heading changes with the cell, so face the way just moved.
      const moved = Math.hypot(p.x - a.x, p.y - a.y)
      if (moved > 1e-4) a.angle = Math.atan2(p.y - a.y, p.x - a.x)
      a.x = p.x; a.y = p.y
    }
  }
}
