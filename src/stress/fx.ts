// What a collapse throws into the air: dust that billows and hangs in the low sun, dark smoke from charges, sparks where
// steel tears, glittering shards of glass, and chunks of whatever broke (brick, concrete, splinters). Each kind is one
// draw call over a fixed pool, so the cost grows with how much is in the air, up to the debris cap.
import {
  AdditiveBlending, BoxGeometry, BufferAttribute, BufferGeometry, CanvasTexture, Color, InstancedMesh, Matrix4, MeshStandardMaterial,
  NormalBlending, Points, Quaternion, ShaderMaterial, UniformsLib, UniformsUtils, Vector3, type Scene, type Texture,
} from "three"
import type { Material as Mat } from "./structure"

/** A soft round puff, drawn once: bright in the middle, falling off to nothing at the edge, with a ragged rim. */
function puffTexture(): CanvasTexture {
  const c = document.createElement("canvas")
  c.width = c.height = 64
  const g = c.getContext("2d")!
  const img = g.createImageData(64, 64)
  let s = 7
  for (let y = 0; y < 64; y++) for (let x = 0; x < 64; x++) {
    const d = Math.hypot(x - 31.5, y - 31.5) / 32
    const fall = d >= 1 ? 0 : d < 0.45 ? 1 - d * 1 : 0.55 * (1 - (d - 0.45) / 0.55)
    s = (s * 1664525 + 1013904223) >>> 0
    const i = (y * 64 + x) * 4
    img.data[i] = img.data[i + 1] = img.data[i + 2] = 255
    img.data[i + 3] = Math.max(0, fall) * (0.75 + (s / 4294967296) * 0.25) * 255
  }
  g.putImageData(img, 0, 0)
  return new CanvasTexture(c)
}

/** Points whose size, colour and opacity are set one by one, fogged like everything else. */
function pointsMaterial(additive: boolean): ShaderMaterial {
  return new ShaderMaterial({
    uniforms: UniformsUtils.merge([UniformsLib.fog, { map: { value: null }, scale: { value: 400 } }]),
    vertexShader: `
      attribute float size; attribute float alpha; attribute vec3 tint;
      varying float vAlpha; varying vec3 vTint;
      uniform float scale;
      #include <fog_pars_vertex>
      void main() {
        vAlpha = alpha;
        // Dust and smoke are lit from above by the low sun: brighter and warmer up high, darker near the ground.
        float lift = clamp(position.y / 14.0, 0.0, 1.0);
        vTint = tint * mix(vec3(0.72, 0.7, 0.68), vec3(1.12, 1.06, 0.96), lift);
        vec4 mvPosition = modelViewMatrix * vec4(position, 1.0);
        gl_PointSize = min(512.0, size * scale / max(0.1, -mvPosition.z));
        gl_Position = projectionMatrix * mvPosition;
        #include <fog_vertex>
      }`,
    fragmentShader: `
      uniform sampler2D map;
      varying float vAlpha; varying vec3 vTint;
      #include <fog_pars_fragment>
      void main() {
        vec4 t = texture2D(map, gl_PointCoord);
        gl_FragColor = vec4(vTint, t.a * vAlpha);
        if (gl_FragColor.a < 0.004) discard;
        #include <fog_fragment>
      }`,
    transparent: true, depthWrite: false, fog: true, blending: additive ? AdditiveBlending : NormalBlending,
  })
}

/** A pool of soft points: dust, smoke or sparks. */
class Cloud {
  readonly points: Points
  private p: Float32Array; private v: Float32Array; private age: Float32Array; private life: Float32Array; private base: Float32Array; private grow: Float32Array
  private size: Float32Array; private alpha: Float32Array; private tint: Float32Array; private peak: Float32Array
  n = 0
  private ring = 0
  constructor(readonly cap: number, map: Texture, additive: boolean, private drag: number, private gravity: number, private lift: number) {
    const g = new BufferGeometry()
    this.p = new Float32Array(cap * 3); this.v = new Float32Array(cap * 3); this.tint = new Float32Array(cap * 3)
    this.age = new Float32Array(cap); this.life = new Float32Array(cap); this.base = new Float32Array(cap); this.grow = new Float32Array(cap)
    this.size = new Float32Array(cap); this.alpha = new Float32Array(cap); this.peak = new Float32Array(cap)
    g.setAttribute("position", new BufferAttribute(this.p, 3)); g.setAttribute("size", new BufferAttribute(this.size, 1))
    g.setAttribute("alpha", new BufferAttribute(this.alpha, 1)); g.setAttribute("tint", new BufferAttribute(this.tint, 3))
    const m = pointsMaterial(additive)
    m.uniforms.map.value = map
    this.points = new Points(g, m)
    this.points.frustumCulled = false
    g.setDrawRange(0, 0)
  }
  setScale(s: number) { (this.points.material as ShaderMaterial).uniforms.scale.value = s }
  spawn(x: number, y: number, z: number, vx: number, vy: number, vz: number, life: number, size: number, grow: number, alpha: number, c: Color, limit: number) {
    if (limit <= 0) return
    const i = this.n < Math.min(this.cap, limit) ? this.n++ : (this.ring = (this.ring + 1) % Math.max(1, Math.min(this.n, limit)))
    this.p[i * 3] = x; this.p[i * 3 + 1] = y; this.p[i * 3 + 2] = z
    this.v[i * 3] = vx; this.v[i * 3 + 1] = vy; this.v[i * 3 + 2] = vz
    this.age[i] = 0; this.life[i] = life; this.base[i] = size; this.grow[i] = grow; this.peak[i] = alpha
    this.tint[i * 3] = c.r; this.tint[i * 3 + 1] = c.g; this.tint[i * 3 + 2] = c.b
  }
  step(dt: number, limit: number) {
    if (this.n > limit) this.n = Math.max(0, limit)
    const k = Math.max(0, 1 - this.drag * dt)
    for (let i = 0; i < this.n; i++) {
      this.age[i] += dt
      if (this.age[i] >= this.life[i]) {
        const last = --this.n
        if (i !== last) {
          for (const a of [this.p, this.v, this.tint]) a.copyWithin(i * 3, last * 3, last * 3 + 3)
          for (const a of [this.age, this.life, this.base, this.grow, this.peak]) a[i] = a[last]
        }
        i--; continue
      }
      this.v[i * 3] *= k; this.v[i * 3 + 2] *= k
      this.v[i * 3 + 1] = this.v[i * 3 + 1] * k - this.gravity * dt + this.lift * dt
      for (let a = 0; a < 3; a++) this.p[i * 3 + a] += this.v[i * 3 + a] * dt
      if (this.p[i * 3 + 1] < 0.05) { this.p[i * 3 + 1] = 0.05; this.v[i * 3 + 1] = Math.abs(this.v[i * 3 + 1]) * 0.2 }
      const t = this.age[i] / this.life[i]
      this.size[i] = this.base[i] * (1 + this.grow[i] * Math.sqrt(t))
      this.alpha[i] = this.peak[i] * Math.min(1, t * 8) * (1 - t) * (1 - t)
    }
    const g = this.points.geometry
    g.setDrawRange(0, this.n)
    for (const name of ["position", "size", "alpha", "tint"]) (g.getAttribute(name) as BufferAttribute).needsUpdate = true
  }
}

/** Solid bits: chunks of masonry, splinters, shards. Lit and shadowed like the buildings. */
class Bits {
  readonly mesh: InstancedMesh
  private p: Float32Array; private v: Float32Array; private w: Float32Array; private q: Float32Array; private life: Float32Array; private s: Float32Array
  n = 0
  private ring = 0
  private m4 = new Matrix4(); private qt = new Quaternion(); private dq = new Quaternion(); private pos = new Vector3(); private scl = new Vector3(); private axis = new Vector3()
  constructor(readonly cap: number, material: MeshStandardMaterial, private flat: boolean) {
    this.mesh = new InstancedMesh(new BoxGeometry(1, 1, 1), material, cap)
    this.mesh.count = 0; this.mesh.frustumCulled = false; this.mesh.castShadow = !flat
    this.p = new Float32Array(cap * 3); this.v = new Float32Array(cap * 3); this.w = new Float32Array(cap * 3); this.q = new Float32Array(cap * 4)
    this.life = new Float32Array(cap); this.s = new Float32Array(cap)
    this.mesh.setColorAt(0, new Color(1, 1, 1))
  }
  spawn(x: number, y: number, z: number, vx: number, vy: number, vz: number, size: number, life: number, c: Color, rand: () => number, limit: number) {
    if (limit <= 0) return
    const i = this.n < Math.min(this.cap, limit) ? this.n++ : (this.ring = (this.ring + 1) % Math.max(1, Math.min(this.n, limit)))
    this.p.set([x, y, z], i * 3); this.v.set([vx, vy, vz], i * 3)
    this.w.set([(rand() - 0.5) * 14, (rand() - 0.5) * 14, (rand() - 0.5) * 14], i * 3)
    this.q.set([0, 0, 0, 1], i * 4)
    this.s[i] = size; this.life[i] = life
    this.mesh.setColorAt(i, c)
  }
  step(dt: number, limit: number) {
    if (this.n > limit) this.n = Math.max(0, limit)
    for (let i = 0; i < this.n; i++) {
      this.life[i] -= dt
      if (this.life[i] <= 0) {
        const last = --this.n
        if (i !== last) {
          for (const [a, k] of [[this.p, 3], [this.v, 3], [this.w, 3], [this.q, 4]] as const) a.copyWithin(i * k, last * k, last * k + k)
          this.s[i] = this.s[last]; this.life[i] = this.life[last]
          const c = new Color(); this.mesh.getColorAt(last, c); this.mesh.setColorAt(i, c)
        }
        i--; continue
      }
      this.v[i * 3 + 1] -= 9.8 * dt
      for (let a = 0; a < 3; a++) this.p[i * 3 + a] += this.v[i * 3 + a] * dt
      const ground = this.p[i * 3 + 1] < this.s[i] * 0.3
      if (ground) { this.p[i * 3 + 1] = this.s[i] * 0.3; this.v[i * 3 + 1] *= -0.25; this.v[i * 3] *= 0.6; this.v[i * 3 + 2] *= 0.6; for (let a = 0; a < 3; a++) this.w[i * 3 + a] *= 0.6 }
      this.qt.fromArray(this.q, i * 4)
      const wl = Math.hypot(this.w[i * 3], this.w[i * 3 + 1], this.w[i * 3 + 2])
      if (wl > 1e-3) { this.axis.set(this.w[i * 3] / wl, this.w[i * 3 + 1] / wl, this.w[i * 3 + 2] / wl); this.dq.setFromAxisAngle(this.axis, wl * dt); this.qt.premultiply(this.dq); this.qt.toArray(this.q, i * 4) }
      const sz = this.s[i] * Math.min(1, this.life[i] * 2)
      this.scl.set(sz, this.flat ? sz * 0.08 : sz * 0.7, this.flat ? sz * 0.7 : sz * 0.85)
      this.pos.fromArray(this.p, i * 3)
      this.m4.compose(this.pos, this.qt, this.scl)
      this.mesh.setMatrixAt(i, this.m4)
    }
    this.mesh.count = this.n
    this.mesh.instanceMatrix.needsUpdate = true
    if (this.mesh.instanceColor) this.mesh.instanceColor.needsUpdate = true
  }
}

/** Colours of the bits and dust each material throws off. */
const CHUNK: Record<Mat, number> = { wood: 0x8a6440, stone: 0xb9ae96, brick: 0x8c3f2a, concrete: 0x9a978f, glass: 0xcfe3ea, steel: 0x3e444a }
const DUST: Record<Mat, number> = { wood: 0x9a8a72, stone: 0xc9bca2, brick: 0xb08a70, concrete: 0xbdb3a2, glass: 0xd9d4c8, steel: 0x8f8a82 }

export interface FxSpawn { x: number; y: number; z: number }

export class Fx {
  private dust: Cloud; private smoke: Cloud; private sparks: Cloud; private flame: Cloud; private ember: Cloud; private chunks: Bits; private shards: Bits
  private c = new Color()
  /** The most of each that may be alive, from the debris setting. */
  private cap = 300
  constructor(scene: Scene, private rand: () => number, reduced: boolean) {
    const puff = puffTexture()
    this.dust = new Cloud(reduced ? 800 : 3000, puff, false, 0.3, 0, 0.1)
    this.smoke = new Cloud(reduced ? 200 : 800, puff, false, 0.25, 0, 0.9)
    this.sparks = new Cloud(1500, puff, true, 0.6, 9.8, 0)
    this.flame = new Cloud(1400, puff, true, 1.5, 0, 4)
    this.ember = new Cloud(900, puff, true, 0.4, -0.6, 0)
    this.chunks = new Bits(2500, new MeshStandardMaterial({ roughness: 0.9, metalness: 0 }), false)
    this.shards = new Bits(1500, new MeshStandardMaterial({ color: 0xffffff, roughness: 0.05, metalness: 0.6, transparent: true, opacity: 0.8 }), true)
    scene.add(this.dust.points, this.smoke.points, this.sparks.points, this.flame.points, this.ember.points, this.chunks.mesh, this.shards.mesh)
  }
  /** Debris cap (from the load level or the Debris setting), and the screen height, which sets how big a puff looks. */
  setCap(cap: number, screenHeight: number) {
    this.cap = cap
    for (const c of [this.dust, this.smoke, this.sparks, this.flame, this.ember]) c.setScale(screenHeight * 0.9)
  }
  /** Dust is most of the look of a collapse, so it gets twice the debris cap (and at least a little when debris is on). */
  private get dustCap() { return this.cap > 0 ? Math.max(400, this.cap * 2) : 0 }

  /** A billow of dust: `size` metres across to start, growing as it drifts and settles. */
  dustCloud(at: FxSpawn, count: number, size: number, mat: Mat, spread = 1) {
    this.c.setHex(DUST[mat])
    for (let k = 0; k < count; k++) {
      const a = this.rand() * Math.PI * 2, r = this.rand() * spread
      this.c.setHex(DUST[mat]).multiplyScalar(0.8 + this.rand() * 0.35)
      this.dust.spawn(at.x + Math.cos(a) * r, at.y + this.rand() * spread * 0.5, at.z + Math.sin(a) * r, Math.cos(a) * (0.6 + this.rand() * 1.6) * spread, 0.3 + this.rand() * 1.4, Math.sin(a) * (0.6 + this.rand() * 1.6) * spread,
        6 + this.rand() * 8, size * (0.6 + this.rand() * 0.8), 3.2, 0.5, this.c, this.dustCap)
    }
  }
  /** The rolling wall of dust when a floor or a wall lands: low, thick, and spreading out along the ground. */
  surge(at: FxSpawn, count: number, mat: Mat, speed: number) {
    for (let k = 0; k < count; k++) {
      const a = (k / count) * Math.PI * 2 + this.rand() * 0.4, sp = speed * (0.6 + this.rand() * 0.6)
      this.c.setHex(DUST[mat]).multiplyScalar(0.78 + this.rand() * 0.3)
      this.dust.spawn(at.x + Math.cos(a), 0.6 + this.rand() * 1.4, at.z + Math.sin(a), Math.cos(a) * sp, 0.2 + this.rand() * 0.8, Math.sin(a) * sp,
        8 + this.rand() * 8, 2 + this.rand() * 1.5, 3.5, 0.55, this.c, this.dustCap)
    }
  }
  /** Dust sifting down from a joint that's about to go. */
  trickle(at: FxSpawn, mat: Mat) {
    this.c.setHex(DUST[mat])
    for (let k = 0; k < 3; k++) this.dust.spawn(at.x + (this.rand() - 0.5), at.y, at.z + (this.rand() - 0.5), 0, -0.6 - this.rand(), 0, 1.6, 0.25, 1.5, 0.5, this.c, this.dustCap)
  }
  smokePlume(at: FxSpawn, count: number) {
    for (let k = 0; k < count; k++) {
      const g = 0.16 + this.rand() * 0.14
      this.c.setRGB(g, g * 0.97, g * 0.93)
      this.smoke.spawn(at.x + (this.rand() - 0.5) * 1.5, at.y + this.rand(), at.z + (this.rand() - 0.5) * 1.5, (this.rand() - 0.5) * 1.5, 1 + this.rand() * 2.5, (this.rand() - 0.5) * 1.5,
        4 + this.rand() * 4, 1.2 + this.rand(), 2.2, 0.55, this.c, Math.round(this.cap * 0.35))
    }
  }
  /** The fireball of a charge: a quick bright ball that rolls upward, then flames licking at the foot for a moment. */
  fireball(at: FxSpawn, count: number) {
    for (let k = 0; k < count; k++) {
      const a = this.rand() * Math.PI * 2, r = this.rand(), early = k < count / 2
      this.c.setRGB(1, 0.45 + this.rand() * 0.35, 0.12 + this.rand() * 0.15).multiplyScalar(early ? 1.4 : 0.9)
      this.flame.spawn(at.x + Math.cos(a) * r * 0.6, at.y + this.rand() * 0.5, at.z + Math.sin(a) * r * 0.6, Math.cos(a) * r * (early ? 6 : 1), (early ? 2 : 0.5) + this.rand() * 2, Math.sin(a) * r * (early ? 6 : 1),
        early ? 0.35 + this.rand() * 0.3 : 0.8 + this.rand() * 1.6, early ? 2.2 : 0.9, early ? 1.4 : 0.6, 0.9, this.c, 1400)
    }
  }
  /** Flames licking up from burning timber; `heat` (0 to 1) makes them taller and brighter. */
  flames(at: FxSpawn, count: number, heat: number) {
    for (let k = 0; k < count; k++) {
      this.c.setRGB(1, 0.38 + this.rand() * 0.3, 0.08 + this.rand() * 0.1).multiplyScalar(0.7 + heat * 0.6)
      this.flame.spawn(at.x + (this.rand() - 0.5) * 0.8, at.y, at.z + (this.rand() - 0.5) * 0.8, (this.rand() - 0.5) * 0.4, 0.8 + heat * 1.6, (this.rand() - 0.5) * 0.4,
        0.5 + this.rand() * 0.6, 0.45 + heat * 0.5, 0.8, 0.85, this.c, 1400)
    }
  }
  /** Embers: sparks that drift up and away on the heat and glow for a few seconds. */
  embers(at: FxSpawn, count: number) {
    for (let k = 0; k < count; k++) {
      this.c.setRGB(1, 0.45 + this.rand() * 0.25, 0.1)
      this.ember.spawn(at.x + (this.rand() - 0.5) * 0.6, at.y, at.z + (this.rand() - 0.5) * 0.6, (this.rand() - 0.5) * 1.6, 1.2 + this.rand() * 2, (this.rand() - 0.5) * 1.6,
        2 + this.rand() * 3, 0.06, -0.3, 1, this.c, 900)
    }
  }
  sparkBurst(at: FxSpawn, count: number, speed = 9) {
    for (let k = 0; k < count; k++) {
      const a = this.rand() * Math.PI * 2, up = this.rand() * 0.9 + 0.1, sp = speed * (0.4 + this.rand())
      this.c.setRGB(1, 0.55 + this.rand() * 0.35, 0.18 + this.rand() * 0.2)
      this.sparks.spawn(at.x, at.y, at.z, Math.cos(a) * sp * (1 - up * 0.5), up * sp, Math.sin(a) * sp * (1 - up * 0.5), 0.35 + this.rand() * 0.6, 0.09, -0.6, 1, this.c, Math.round(this.cap * 0.5))
    }
  }
  chunkBurst(at: FxSpawn, count: number, mat: Mat, size: number, speed = 6) {
    for (let k = 0; k < count; k++) {
      const a = this.rand() * Math.PI * 2, up = this.rand() * 0.8 + 0.2, sp = speed * (0.3 + this.rand())
      this.c.setHex(CHUNK[mat]).multiplyScalar(0.75 + this.rand() * 0.4)
      this.chunks.spawn(at.x, at.y, at.z, Math.cos(a) * sp, up * sp, Math.sin(a) * sp, size * (0.4 + this.rand() * 0.8), 2.5 + this.rand() * 3, this.c, this.rand, this.cap)
    }
  }
  shatter(at: FxSpawn, count: number, spread: number) {
    for (let k = 0; k < count; k++) {
      const a = this.rand() * Math.PI * 2, sp = 1.5 + this.rand() * 4
      this.c.setRGB(0.75 + this.rand() * 0.2, 0.88 + this.rand() * 0.1, 0.95)
      this.shards.spawn(at.x + (this.rand() - 0.5) * spread, at.y + (this.rand() - 0.5) * spread, at.z + (this.rand() - 0.5) * spread, Math.cos(a) * sp, this.rand() * 3, Math.sin(a) * sp, 0.12 + this.rand() * 0.25, 2 + this.rand() * 2, this.c, this.rand, Math.round(this.cap * 0.6))
    }
  }
  step(dt: number) {
    this.dust.step(dt, this.dustCap); this.smoke.step(dt, Math.round(this.cap * 0.35)); this.sparks.step(dt, Math.round(this.cap * 0.5)); this.flame.step(dt, 1400); this.ember.step(dt, 900)
    this.chunks.step(dt, this.cap); this.shards.step(dt, Math.round(this.cap * 0.6))
  }
  /** How much is in the air, for the HUD. */
  count() { return this.dust.n + this.smoke.n + this.sparks.n + this.flame.n + this.ember.n + this.chunks.n + this.shards.n }
  clear() { for (const c of [this.dust, this.smoke, this.sparks, this.flame, this.ember]) c.n = 0; this.chunks.n = 0; this.shards.n = 0 }
}
