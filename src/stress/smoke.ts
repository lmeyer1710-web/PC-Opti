// Smoke and dust for the demolition yard: soft grey cubes that rise, swell and thin out. Pure maths, so it can be tested without a renderer.

/** Size of a puff at `age` (0 at birth, 1 at the end of its life): it swells fast, then shrinks away. */
export function puffSize(base: number, age: number): number {
  if (age >= 1) return 0
  const swell = Math.min(1, age / 0.25)
  const fade = age < 0.6 ? 1 : 1 - (age - 0.6) / 0.4
  return base * (0.4 + 1.4 * swell) * fade
}

export class Smoke {
  readonly p: Float32Array
  readonly v: Float32Array
  readonly age: Float32Array
  readonly life: Float32Array
  readonly base: Float32Array
  n = 0
  private ring = 0
  constructor(readonly cap: number, private rand: () => number = Math.random) {
    this.p = new Float32Array(cap * 3); this.v = new Float32Array(cap * 3)
    this.age = new Float32Array(cap); this.life = new Float32Array(cap); this.base = new Float32Array(cap)
  }
  /** `spread` is how wide the plume starts, in metres. At the cap the oldest puff is reused. */
  spawn(at: { x: number; y: number; z: number }, count: number, spread: number, lifeScale = 1): void {
    for (let k = 0; k < count; k++) {
      const i = this.n < this.cap ? this.n++ : (this.ring = (this.ring + 1) % this.cap)
      const a = this.rand() * Math.PI * 2, r = this.rand() * spread
      this.p.set([at.x + Math.cos(a) * r, at.y + this.rand() * 0.8, at.z + Math.sin(a) * r], i * 3)
      this.v.set([Math.cos(a) * r * 0.25 + (this.rand() - 0.5) * 0.6, 1.2 + this.rand() * 2.2, Math.sin(a) * r * 0.25 + (this.rand() - 0.5) * 0.6], i * 3)
      this.age[i] = 0; this.life[i] = (2.2 + this.rand() * 2.2) * lifeScale; this.base[i] = 0.6 + this.rand() * 0.9
    }
  }
  step(dt: number): void {
    for (let i = 0; i < this.n; i++) {
      this.age[i] += dt
      if (this.age[i] >= this.life[i]) {
        const last = --this.n
        if (i !== last) {
          this.p.copyWithin(i * 3, last * 3, last * 3 + 3); this.v.copyWithin(i * 3, last * 3, last * 3 + 3)
          this.age[i] = this.age[last]; this.life[i] = this.life[last]; this.base[i] = this.base[last]
        }
        i--; continue
      }
      const drag = Math.max(0, 1 - 0.6 * dt)
      for (let k = 0; k < 3; k++) { this.v[i * 3 + k] *= drag; this.p[i * 3 + k] += this.v[i * 3 + k] * dt }
    }
  }
  sizeOf(i: number): number { return puffSize(this.base[i], this.age[i] / this.life[i]) }
}
