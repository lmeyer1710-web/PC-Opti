// Cars that drive round the city on their own, in lanes, turning at crossings and stopping for whatever is in front.
import { BLOCKS, PERIOD, ROAD, SIZE, rng, type City } from "./city"
import { lightFor } from "./signals"

/** 0 east, 1 south, 2 west, 3 north. */
export type Dir = 0 | 1 | 2 | 3
export const DIRS = [[1, 0], [0, 1], [-1, 0], [0, -1]] as const

export interface Car {
  id: number
  /** The middle of the car, in cells. */
  x: number
  y: number
  dir: Dir
  speed: number
  color: number
  /** Seconds spent stopped. */
  stuck: number
  /** Seconds left in which it ignores cross traffic after being stopped too long. */
  ghost: number
}

export interface Blocker { x: number; y: number }

const CRUISE = 6
const ACCEL = 7
const BRAKE = 18
/** The gentler braking a car plans for when it sees a red light ahead. */
const COMFORT = 8
/** How far ahead of a crossing a car starts to look at its light. */
const SIGHT = 16
/** How far before the crossing's edge a stopped car's middle waits. */
const STOP_GAP = 2
/** Closer than this to a red light, a car waits for green rather than guessing when it will change. */
const WAIT_FOR_GREEN = 8
const TURN_CHANCE = 0.25
const COLORS = [0xd9534f, 0x4f8fd9, 0xe8c547, 0x5fb878, 0xe08a3c, 0xb06ad9, 0xeeeeee, 0x333a44]

const along = (d: Dir) => (d % 2 === 0 ? "x" : "y") as "x" | "y"
const across = (d: Dir) => (d % 2 === 0 ? "y" : "x") as "x" | "y"
const sign = (d: Dir) => (d === 0 || d === 1 ? 1 : -1)
/** Where the lane for a direction sits inside a road that starts at `start`. East and south use one side, west and north the other. */
const lane = (d: Dir, start: number) => start + (sign(d) > 0 ? 1 : 3)

export class Traffic {
  cars: Car[] = []
  private rand: () => number
  private nextId = 1
  /** How long each car has been held at a crossing waiting for room to turn. */
  private held = new WeakMap<Car, number>()
  private dt = 0
  /** Seconds since the traffic started; the lights follow it. */
  clock = 0

  constructor(_city: City, count: number, seed: number) {
    this.rand = rng(seed * 7919 + 13)
    let tries = 0
    while (this.cars.length < count && tries++ < count * 50) this.spawn()
  }

  private spawn() {
    const d = Math.floor(this.rand() * 4) as Dir
    const road = Math.floor(this.rand() * (BLOCKS + 1)) * PERIOD
    const s = 6 + this.rand() * (SIZE - 12)
    const pos = { x: 0, y: 0 }
    pos[along(d)] = s
    pos[across(d)] = lane(d, road)
    if (this.cars.some((c) => Math.hypot(c.x - pos.x, c.y - pos.y) < 4)) return
    this.cars.push({ id: this.nextId++, x: pos.x, y: pos.y, dir: d, speed: CRUISE * 0.5, color: COLORS[Math.floor(this.rand() * COLORS.length)], stuck: 0, ghost: 0 })
  }

  remove(car: Car) { this.cars = this.cars.filter((c) => c !== car) }

  step(dt: number, extra: Blocker[]) {
    this.dt = dt
    this.clock += dt
    const others: Blocker[] = [...extra, ...this.cars]
    for (const c of this.cars) {
      const [vx, vy] = DIRS[c.dir]
      const reach = 3.2 + c.speed * 0.4
      let blocked = false
      for (const o of others) {
        if (o === c) continue
        const dx = o.x - c.x, dy = o.y - c.y
        const ahead = dx * vx + dy * vy, side = Math.abs(dx * vy - dy * vx)
        if (ahead <= 0 || ahead >= reach) continue
        // A car in the same lane always counts. One across the road only counts while this car isn't waiting its turn too long.
        if (side < 0.7 || (side < 1.5 && c.ghost <= 0)) { blocked = true; break }
      }
      const target = blocked ? 0 : Math.min(CRUISE, this.lightLimit(c))
      c.speed = c.speed < target ? Math.min(target, c.speed + ACCEL * dt) : Math.max(target, c.speed - BRAKE * dt)
      c.stuck = c.speed < 0.1 ? c.stuck + dt : 0
      if (c.ghost > 0) c.ghost -= dt
      else if (c.stuck > 3) { c.ghost = 2; c.stuck = 0 }
      this.advance(c, c.speed * dt)
    }
  }

  /** The fastest the car may go given the light at the next crossing on its road: no limit on green, a smooth stop at the line on red. */
  private lightLimit(c: Car): number {
    const a = along(c.dir), sg = sign(c.dir)
    const pos = c[a], cross = Math.floor(c[across(c.dir)] / PERIOD)
    for (let n = 0; n <= BLOCKS; n++) {
      const k = sg > 0 ? n : BLOCKS - n // in the order the car meets them
      const line = sg > 0 ? k * PERIOD - STOP_GAP : k * PERIOD + ROAD + STOP_GAP
      const edge = sg > 0 ? k * PERIOD : k * PERIOD + ROAD
      if (sg * (edge - pos) < 0) continue // already inside or past this crossing
      const d = Math.max(0, sg * (line - pos))
      if (d > SIGHT) return Infinity
      // Judge the light as it will be when the car gets there, assuming it keeps up a good speed: a car already close on yellow carries on.
      const eta = (d + STOP_GAP) / Math.max(c.speed, CRUISE * 0.8)
      const at = this.clock + eta + 0.6
      const light = a === "x" ? lightFor("x", k, cross, at) : lightFor("y", cross, k, at)
      const now = a === "x" ? lightFor("x", k, cross, this.clock) : lightFor("y", cross, k, this.clock)
      // A car close to the line waits for the light itself to change; a far one may roll up to a light that will have changed by then.
      if (light !== "red" && !(now === "red" && d < WAIT_FOR_GREEN)) return Infinity
      return d <= 0.05 ? 0 : Math.sqrt(2 * COMFORT * d)
    }
    return Infinity
  }

  private advance(c: Car, dist: number) {
    if (dist <= 0) return
    const a = along(c.dir), sg = sign(c.dir)
    const before = c[a], after = before + sg * dist
    // Look for a lane of a crossing road that this move passes: that is a place to turn.
    let turnAt: { t: number; dir: Dir } | null = null
    for (let k = 0; k <= BLOCKS && !turnAt; k++) {
      const options: { t: number; dir: Dir }[] = [
        { t: k * PERIOD + 1, dir: (a === "x" ? 1 : 0) as Dir },
        { t: k * PERIOD + 3, dir: (a === "x" ? 3 : 2) as Dir },
      ]
      if (sg < 0) options.reverse()
      for (const o of options) {
        if (!(sg > 0 ? before < o.t && o.t <= after : after <= o.t && o.t < before)) continue
        if (!this.canTurn(c, o.dir)) continue
        const forced = !this.moreTurnsAhead(c, o.t)
        if (!forced && this.rand() >= TURN_CHANCE) continue
        // Never turn into a lane right in front of, or just behind, another car.
        const px = a === "x" ? o.t : c.x, py = a === "x" ? c.y : o.t
        const room = forced && (this.held.get(c) ?? 0) > 1.5 ? 1.6 : 4
        if (this.cars.some((d) => d !== c && Math.hypot(d.x - px, d.y - py) < room)) {
          if (forced) { c[a] = o.t - sg * 0.01; c.speed = 0; this.held.set(c, (this.held.get(c) ?? 0) + this.dt); return }
          continue
        }
        this.held.delete(c)
        turnAt = o; break
      }
    }
    if (!turnAt) { c[a] = after; return }
    // Drive up to the crossing lane, turn into it and use what is left of the move going the new way.
    const rest = Math.abs(after - turnAt.t)
    c[a] = turnAt.t
    c.dir = turnAt.dir
    const b = along(c.dir)
    c[b] += sign(c.dir) * rest
  }

  /** Whether the road that the turn leads onto goes on in that direction from where the car is. */
  private canTurn(c: Car, to: Dir): boolean {
    const here = Math.floor(c[across(c.dir)] / PERIOD)
    return sign(to) > 0 ? here < BLOCKS : here > 0
  }

  /** Whether there is another place further along this road where the car can turn, so that it is not forced to now. */
  private moreTurnsAhead(c: Car, t: number): boolean {
    const sg = sign(c.dir)
    for (let k = 0; k <= BLOCKS; k++) {
      for (const [off, to] of [[1, 0], [3, 1]] as const) {
        const tt = k * PERIOD + off
        if (sg > 0 ? tt <= t : tt >= t) continue
        const dir = ((along(c.dir) === "x" ? (to === 0 ? 1 : 3) : (to === 0 ? 0 : 2))) as Dir
        if (this.canTurn(c, dir)) return true
      }
    }
    return false
  }
}
