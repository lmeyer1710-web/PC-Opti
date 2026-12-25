// Fire: timber near a blast catches, and burns for half a minute or so with flames, embers and smoke. Fire spreads to
// wood it is joined to, chars what it burns, and eats at the joints, so a burning timber frame weakens and comes down
// by itself. The flames, embers and light are only for show; the weakening goes through the physics like any damage.
import type { PointLight } from "three"
import type { Fx } from "./fx"
import type { PhysicsWorld } from "./physics-host"
import { materialOf } from "./structure"

/** Most pieces that can burn at once. */
export const MAX_BURNING = 60
/** Joint strength a burning piece loses each second (a timber joint holds about 15 to 60). */
export const BURN_DAMAGE = 2.2
/** Chance a second that fire spreads along a joint from a burning piece to the wood it touches. */
export const SPREAD = 0.12

interface Burning { age: number; life: number; next: number }

export class Fires {
  readonly burning = new Map<number, Burning>()
  private tick = 0
  private lightClock = 0
  /** `world` gives the current physics, which is replaced when the block is built again. */
  constructor(private world: () => PhysicsWorld, private fx: Fx, private rand: () => number, private lights: PointLight[]) {}

  /** Lights the wood within `radius` metres of `at`. */
  ignite(at: { x: number; y: number; z: number }, radius: number) {
    for (const p of this.world().pieces.values()) {
      if (this.burning.size >= MAX_BURNING) return
      if (materialOf(p) !== "wood" || this.burning.has(p.id)) continue
      const t = this.world().transform(p.id)
      if (Math.hypot(t.x - at.x, t.y - at.y, t.z - at.z) < radius) this.light(p.id)
    }
  }

  private light(id: number) {
    if (this.burning.size >= MAX_BURNING || this.burning.has(id)) return
    this.burning.set(id, { age: 0, life: 25 + this.rand() * 25, next: 0 })
  }

  /** `char` is told how far each burning piece has charred (0 to 1), to darken it. */
  step(dt: number, char: (id: number, k: number) => void) {
    if (!this.burning.size) { for (const l of this.lights) l.intensity = 0; return }
    this.tick += dt
    const spread = this.tick >= 0.5
    for (const [id, b] of this.burning) {
      if (!this.world().pieces.has(id)) { this.burning.delete(id); continue }
      b.age += dt
      if (b.age >= b.life) { this.burning.delete(id); char(id, 1); continue }
      const t = this.world().transform(id)
      // Strongest in the middle of its life, guttering at the end.
      const heat = Math.min(1, b.age / 3) * Math.min(1, (b.life - b.age) / 6)
      b.next -= dt
      if (b.next <= 0) {
        b.next = 0.12 + this.rand() * 0.2
        this.fx.flames({ x: t.x, y: t.y + 0.2, z: t.z }, 2 + Math.round(heat * 3), heat)
        if (this.rand() < 0.5) this.fx.embers({ x: t.x, y: t.y + 0.4, z: t.z }, 1 + Math.round(heat * 2))
        if (this.rand() < 0.25) this.fx.smokePlume({ x: t.x, y: t.y + 1, z: t.z }, 1)
      }
      char(id, b.age / b.life)
    }
    if (spread) {
      const secs = this.tick
      this.tick = 0
      // The fire eats at the joints of everything burning, and creeps along joints to the wood next to it.
      this.world().weaken(this.burning.keys(), BURN_DAMAGE * secs)
      const reach = 1 - Math.pow(1 - SPREAD, secs)
      for (const j of this.world().joints) {
        const a = this.burning.has(j.a), b = this.burning.has(j.b)
        if (a === b) continue
        const other = a ? j.b : j.a
        const p = this.world().pieces.get(other)
        if (p && materialOf(p) === "wood" && this.rand() < reach) this.light(other)
      }
    }
    // Firelight: a few lights over the biggest fires, flickering.
    this.lightClock += dt
    const ids = [...this.burning.keys()]
    this.lights.forEach((l, k) => {
      const id = ids[Math.floor((k + 0.5) * ids.length / this.lights.length)]
      if (id === undefined || k >= ids.length) { l.intensity = 0; return }
      const t = this.world().transform(id)
      l.position.set(t.x, t.y + 1, t.z)
      l.intensity = 18 * (0.75 + 0.25 * Math.sin(this.lightClock * 17 + k * 3) * Math.sin(this.lightClock * 7.3 + k))
    })
  }

  clear() { this.burning.clear(); for (const l of this.lights) l.intensity = 0 }
}
