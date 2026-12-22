// The player: on foot, or at the wheel of a car. Collision is by grid cell, so nothing can end up inside a building.
import type { City } from "./city"
import type { Blocker, Car, Traffic } from "./traffic"

export const WALK_SPEED = 5
const WALK_RADIUS = 0.3
const REACH = 3
/** A car must be nearly stopped before you can get out. */
const EXIT_SPEED = 1.5
const MAX_SPEED = 14
const MAX_REVERSE = 4

export interface DrivenCar {
  x: number
  y: number
  /** Radians, 0 pointing east and growing towards south. */
  angle: number
  speed: number
  color: number
}

export class World {
  player = { x: 0, y: 0, angle: 0 }
  mode: "walk" | "drive" = "walk"
  car: DrivenCar | null = null
  parked: DrivenCar[] = []

  constructor(public city: City, public traffic: Traffic) {}

  private free(x: number, y: number) { return !this.city.solid(Math.floor(x), Math.floor(y)) }

  private freeBody(x: number, y: number, r: number) {
    return this.free(x - r, y - r) && this.free(x + r, y - r) && this.free(x - r, y + r) && this.free(x + r, y + r)
  }

  /** Moves on foot in the direction (mx, my), where length 1 is full speed. Slides along walls. */
  walk(dt: number, mx: number, my: number) {
    const len = Math.hypot(mx, my)
    if (len < 1e-6) return
    const k = Math.min(1, len) / len
    const dx = mx * k * WALK_SPEED * dt, dy = my * k * WALK_SPEED * dt
    const p = this.player
    if (this.freeBody(p.x + dx, p.y, WALK_RADIUS)) p.x += dx
    if (this.freeBody(p.x, p.y + dy, WALK_RADIUS)) p.y += dy
    p.angle = Math.atan2(my, mx)
  }

  /** Throttle runs from -1 (brake or reverse) to 1, steer from -1 (left) to 1. */
  drive(dt: number, throttle: number, steer: number) {
    const c = this.car
    if (!c) return
    if (throttle > 0) c.speed = Math.min(MAX_SPEED, c.speed + (c.speed < 0 ? 22 : 9) * throttle * dt)
    else if (throttle < 0) c.speed = Math.max(-MAX_REVERSE, c.speed + (c.speed > 0 ? -22 : -6) * -throttle * dt)
    else c.speed = Math.abs(c.speed) < 0.2 ? 0 : c.speed - Math.sign(c.speed) * 4 * dt
    c.angle += steer * c.speed * 0.22 * dt
    const nx = c.x + Math.cos(c.angle) * c.speed * dt, ny = c.y + Math.sin(c.angle) * c.speed * dt
    if (this.carFits(nx, ny, c.angle) && !this.hitsOther(nx, ny)) { c.x = nx; c.y = ny }
    else c.speed = Math.abs(c.speed) > 2 ? -c.speed * 0.25 : 0
    this.player.x = c.x; this.player.y = c.y
  }

  private carFits(x: number, y: number, a: number) {
    const fx = Math.cos(a), fy = Math.sin(a)
    for (const [l, s] of [[1, 0], [-1, 0], [1, 0.5], [1, -0.5], [-1, 0.5], [-1, -0.5], [0, 0]]) {
      if (!this.free(x + fx * l - fy * s, y + fy * l + fx * s)) return false
    }
    return true
  }

  private hitsOther(x: number, y: number) {
    return this.parked.some((p) => Math.hypot(p.x - x, p.y - y) < 1.8) || this.traffic.cars.some((c) => Math.hypot(c.x - x, c.y - y) < 1.8)
  }

  /** Things that traffic must not drive into. */
  blockers(): Blocker[] {
    const out: Blocker[] = this.parked.map((p) => ({ x: p.x, y: p.y }))
    if (this.car) out.push({ x: this.car.x, y: this.car.y })
    else out.push({ x: this.player.x, y: this.player.y })
    return out
  }

  /** Gets into the nearest car, or out of the one being driven. Returns false when it can't. */
  toggleCar(): boolean {
    if (this.mode === "drive") return this.getOut()
    const p = this.player
    let best: { d: number; ai?: Car; parked?: DrivenCar } | null = null
    for (const c of this.traffic.cars) { const d = Math.hypot(c.x - p.x, c.y - p.y); if (d <= REACH && (!best || d < best.d)) best = { d, ai: c } }
    for (const c of this.parked) { const d = Math.hypot(c.x - p.x, c.y - p.y); if (d <= REACH && (!best || d < best.d)) best = { d, parked: c } }
    if (!best) return false
    if (best.ai) {
      const c = best.ai
      this.traffic.remove(c)
      this.car = { x: c.x, y: c.y, angle: (c.dir * Math.PI) / 2, speed: 0, color: c.color }
    } else {
      this.parked = this.parked.filter((q) => q !== best!.parked)
      this.car = { ...best.parked!, speed: 0 }
    }
    this.mode = "drive"
    return true
  }

  private getOut(): boolean {
    const c = this.car
    if (!c || Math.abs(c.speed) > EXIT_SPEED) return false
    const sx = -Math.sin(c.angle), sy = Math.cos(c.angle)
    const spots = [[2, 1], [-2, 1], [2.6, 2], [-2.6, 2], [0, 3], [0, -3]]
    for (const [side] of spots.slice(0, 4)) {
      const x = c.x + sx * side, y = c.y + sy * side
      if (this.freeBody(x, y, WALK_RADIUS)) {
        this.player.x = x; this.player.y = y
        this.parked.push({ ...c, speed: 0 })
        this.car = null
        this.mode = "walk"
        return true
      }
    }
    for (const [fx, fy] of [[3, 0], [-3, 0]]) {
      const x = c.x + Math.cos(c.angle) * fx + fy, y = c.y + Math.sin(c.angle) * fx
      if (this.freeBody(x, y, WALK_RADIUS)) {
        this.player.x = x; this.player.y = y
        this.parked.push({ ...c, speed: 0 })
        this.car = null
        this.mode = "walk"
        return true
      }
    }
    return false
  }
}
