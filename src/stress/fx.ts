// What a collapse throws into the air: dust that billows and hangs in the low sun, dark smoke from charges, sparks where
// steel tears, glittering shards of glass, and chunks of whatever broke (brick, concrete, splinters).
//
// All of it is moved by the graphics card. Each particle is written once, when it is thrown (where from, how fast, when,
// for how long), and its shader works out where it is now from the time alone: flight under gravity and air drag, smoke
// and flames rising, a little wind and swirl, chunks bouncing on the ground and coming to rest. So the processor's only
// work is writing the new ones, and only the new ones are sent to the card each frame. That lets a high load level
// keep tens of thousands of particles in the air, which is both the look of a real collapse and real work for the card.
import {
  AdditiveBlending, BoxGeometry, BufferAttribute, BufferGeometry, Color, DataTexture, LinearFilter, DynamicDrawUsage, InstancedBufferAttribute, InstancedMesh,
  MeshDepthMaterial, MeshStandardMaterial, NormalBlending, Points, RGBADepthPacking, ShaderMaterial, UniformsLib, UniformsUtils, type Scene, type Texture,
} from "three"
import type { Material as Mat } from "./structure"

/** A soft round puff, drawn once: bright in the middle, falling off to nothing at the edge, with a ragged rim. */
function puffTexture(): DataTexture {
  const data = new Uint8Array(64 * 64 * 4)
  let s = 7
  for (let y = 0; y < 64; y++) for (let x = 0; x < 64; x++) {
    const d = Math.hypot(x - 31.5, y - 31.5) / 32
    const fall = d >= 1 ? 0 : d < 0.45 ? 1 - d * 1 : 0.55 * (1 - (d - 0.45) / 0.55)
    s = (s * 1664525 + 1013904223) >>> 0
    const i = (y * 64 + x) * 4
    data[i] = data[i + 1] = data[i + 2] = 255
    data[i + 3] = Math.max(0, fall) * (0.75 + (s / 4294967296) * 0.25) * 255
  }
  const t = new DataTexture(data, 64, 64)
  t.magFilter = t.minFilter = LinearFilter
  t.needsUpdate = true
  return t
}

/** The clock every particle shader reads, in seconds since the block was built. */
type Clock = { value: number }

/** How a kind of soft particle moves: air drag (per second), gravity, lift (smoke and flames rise), swirl. */
interface Motion { drag: number; gravity: number; lift: number; swirl: number }

/**
 * Points that move themselves. Position at age t, with drag k and a steady pull a = lift − gravity (upward):
 * v(t) = v0·e^(−kt) + a/k·(1 − e^(−kt)), integrated once more for where it is.
 */
function pointsMaterial(additive: boolean, motion: Motion): ShaderMaterial {
  return new ShaderMaterial({
    uniforms: UniformsUtils.merge([UniformsLib.fog, { map: { value: null }, scale: { value: 400 } }]),
    vertexShader: `
      attribute vec3 vel; attribute vec3 tint;
      attribute float birth; attribute float life; attribute float size; attribute float grow; attribute float peak; attribute float seed;
      uniform float time; uniform float scale; uniform vec3 wind;
      varying float vAlpha; varying vec3 vTint;
      #include <fog_pars_vertex>
      const float K = ${Math.max(1e-3, motion.drag).toFixed(4)};
      const float A = ${(motion.lift - motion.gravity).toFixed(4)};
      const float SWIRL = ${motion.swirl.toFixed(3)};
      void main() {
        float age = time - birth;
        float t = age / life;
        if (age < 0.0 || t >= 1.0) { gl_Position = vec4(2.0, 2.0, 2.0, 1.0); gl_PointSize = 0.0; return; }
        float e = exp(-K * age), f = (1.0 - e) / K;
        vec3 p = position + vel * f;
        p.y += A / K * (age - f);
        // Drift on the wind and a slow swirl, both growing with age, so a cloud spreads and turns as it hangs.
        p += wind * age * (0.3 + 0.7 * t);
        float sw = SWIRL * pow(age, 0.7);
        p += sw * vec3(sin(seed * 6.28 + age * 0.7), 0.4 * sin(seed * 17.0 + age * 0.5), cos(seed * 9.1 + age * 0.6));
        p.y = max(p.y, 0.05);
        vAlpha = peak * min(1.0, t * 8.0) * (1.0 - t) * (1.0 - t);
        // Lit from above by the low sun: brighter and warmer up high, darker near the ground.
        float lift = clamp(p.y / 14.0, 0.0, 1.0);
        vTint = tint * mix(vec3(0.72, 0.7, 0.68), vec3(1.12, 1.06, 0.96), lift);
        vec4 mvPosition = modelViewMatrix * vec4(p, 1.0);
        gl_PointSize = min(512.0, size * (1.0 + grow * sqrt(t)) * scale / max(0.1, -mvPosition.z));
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

/**
 * A ring of particles written once each. `dirty` is the stretch of slots written since the last upload (it can wrap
 * past the end of the ring), so each frame only that stretch goes to the graphics card.
 */
class Ring {
  /** Next slot to write, and how many slots have ever been used (the draw range). */
  next = 0
  used = 0
  private lo = -1
  private wrapped = false
  /** When each slot's particle dies (in clock seconds), to count what's alive. */
  readonly death: Float32Array
  constructor(readonly capacity: number) { this.death = new Float32Array(capacity) }
  /** A slot for a new particle, going round within the first `limit` slots. */
  take(limit: number): number {
    const lim = Math.max(1, Math.min(this.capacity, limit))
    if (this.next >= lim) { this.next = 0; this.wrapped = true }
    const i = this.next++
    if (this.lo < 0) this.lo = i
    this.used = Math.max(this.used, i + 1)
    return i
  }
  /** Sends the slots written since last time: one stretch, or two when the ring went round. */
  flush(attrs: BufferAttribute[]) {
    if (this.lo < 0) return
    // Usually one stretch; two when the ring went round; all of it when it went round past where this frame started.
    const ranges: [number, number][] = !this.wrapped ? [[this.lo, this.next - this.lo]] : this.next >= this.lo ? [[0, this.used]] : [[this.lo, this.used - this.lo], [0, this.next]]
    for (const a of attrs) {
      a.clearUpdateRanges()
      for (const [s, n] of ranges) if (n > 0) a.addUpdateRange(s * a.itemSize, n * a.itemSize)
      a.needsUpdate = true
    }
    this.lo = -1; this.wrapped = false
  }
  alive(now: number) { let n = 0; for (let i = 0; i < this.used; i++) if (this.death[i] > now) n++; return n }
  clear() { this.next = 0; this.used = 0; this.lo = -1; this.wrapped = false; this.death.fill(0) }
}

/** A pool of soft points: dust, smoke, sparks, flames or embers. */
class Cloud {
  readonly points: Points
  readonly ring: Ring
  private attrs: BufferAttribute[]
  private p: Float32Array; private v: Float32Array; private tint: Float32Array
  private birth: Float32Array; private life: Float32Array; private size: Float32Array; private grow: Float32Array; private peak: Float32Array; private seed: Float32Array
  constructor(capacity: number, map: Texture, additive: boolean, motion: Motion, private clock: Clock, wind: { value: number[] }) {
    this.ring = new Ring(capacity)
    const g = new BufferGeometry()
    const f = (k: number) => new Float32Array(capacity * k)
    this.p = f(3); this.v = f(3); this.tint = f(3)
    this.birth = f(1).fill(-1e9); this.life = f(1).fill(1); this.size = f(1); this.grow = f(1); this.peak = f(1); this.seed = f(1)
    const add = (name: string, a: Float32Array, k: number) => { const b = new BufferAttribute(a, k); b.setUsage(DynamicDrawUsage); g.setAttribute(name, b); return b }
    this.attrs = [add("position", this.p, 3), add("vel", this.v, 3), add("tint", this.tint, 3), add("birth", this.birth, 1), add("life", this.life, 1), add("size", this.size, 1), add("grow", this.grow, 1), add("peak", this.peak, 1), add("seed", this.seed, 1)]
    const m = pointsMaterial(additive, motion)
    m.uniforms.map.value = map
    m.uniforms.time = clock
    m.uniforms.wind = wind
    this.points = new Points(g, m)
    this.points.frustumCulled = false
    g.setDrawRange(0, 0)
  }
  setScale(s: number) { (this.points.material as ShaderMaterial).uniforms.scale.value = s }
  spawn(x: number, y: number, z: number, vx: number, vy: number, vz: number, life: number, size: number, grow: number, alpha: number, c: Color, limit: number, seed: number) {
    if (limit <= 0) return
    const i = this.ring.take(limit)
    this.p[i * 3] = x; this.p[i * 3 + 1] = y; this.p[i * 3 + 2] = z
    this.v[i * 3] = vx; this.v[i * 3 + 1] = vy; this.v[i * 3 + 2] = vz
    this.tint[i * 3] = c.r; this.tint[i * 3 + 1] = c.g; this.tint[i * 3 + 2] = c.b
    this.birth[i] = this.clock.value; this.life[i] = life; this.size[i] = size; this.grow[i] = grow; this.peak[i] = alpha; this.seed[i] = seed
    this.ring.death[i] = this.clock.value + life
  }
  flush() { this.ring.flush(this.attrs); this.points.geometry.setDrawRange(0, this.ring.used) }
  clear() { this.ring.clear(); this.birth.fill(-1e9); this.attrs[3].clearUpdateRanges(); this.attrs[3].needsUpdate = true; this.points.geometry.setDrawRange(0, 0) }
}

/**
 * Where a bit is at age t: thrown, it flies under gravity until it lands, bounces once at a quarter of the speed it hit
 * with (sliding on at 60% of its sideways speed and spinning slower), then lies where it came down. Its size shrinks to
 * nothing over its last half second.
 */
const BIT_MOTION = `
  attribute vec3 iStart; attribute vec3 iVel; attribute vec3 iSpin; attribute float iBirth; attribute float iLife; attribute float iSize;
  uniform float time;
  vec3 bitTurn(vec3 v, vec3 axis, float a) { return v * cos(a) + cross(axis, v) * sin(a) + axis * dot(axis, v) * (1.0 - cos(a)); }
  void bitPlace(inout vec3 local, inout vec3 nrm) {
    float age = time - iBirth;
    if (age < 0.0 || age > iLife) { local = vec3(0.0, -50.0, 0.0); return; }
    const float G = 9.8;
    float h = iSize * 0.3;
    float t1 = (iVel.y + sqrt(max(0.0, iVel.y * iVel.y + 2.0 * G * max(iStart.y - h, 0.0)))) / G;
    vec3 p; float spun;
    if (age < t1) { p = iStart + iVel * age; p.y -= 0.5 * G * age * age; spun = age; }
    else {
      float u = 0.25 * (G * t1 - iVel.y);
      float tb = min(age - t1, 2.0 * u / G);
      p = iStart + iVel * t1 + vec3(iVel.x, 0.0, iVel.z) * 0.6 * tb;
      p.y = h + u * tb - 0.5 * G * tb * tb;
      spun = t1 + 0.6 * tb;
    }
    float w = length(iSpin);
    vec3 axis = w > 1e-3 ? iSpin / w : vec3(0.0, 1.0, 0.0);
    float sz = iSize * min(1.0, (iLife - age) * 2.0);
    local = bitTurn(local * SHAPE * sz, axis, w * spun) + p;
    nrm = bitTurn(nrm, axis, w * spun);
  }
`

/** Makes a lit material (and its shadow) draw a bit where its motion puts it, in place of the instance matrix. */
function bitMaterial<T extends MeshStandardMaterial | MeshDepthMaterial>(m: T, flat: boolean, clock: Clock): T {
  const shape = flat ? "vec3(1.0, 0.08, 0.7)" : "vec3(1.0, 0.7, 0.85)"
  m.onBeforeCompile = (shader) => {
    shader.uniforms.time = clock
    shader.vertexShader = `#define SHAPE ${shape}\n${BIT_MOTION}\n${shader.vertexShader}`
      .replace("#include <begin_vertex>", "vec3 transformed = vec3(position);\n{ vec3 nIgnore = vec3(0.0, 1.0, 0.0); bitPlace(transformed, nIgnore); }")
    if (shader.vertexShader.includes("#include <beginnormal_vertex>")) {
      shader.vertexShader = shader.vertexShader
        .replace("#include <beginnormal_vertex>", "vec3 objectNormal = vec3(normal);\n#ifdef USE_TANGENT\nvec3 objectTangent = vec3(tangent.xyz);\n#endif\n{ vec3 pIgnore = vec3(0.0); bitPlace(pIgnore, objectNormal); }")
    }
  }
  m.customProgramCacheKey = () => `bits-${flat ? "flat" : "chunk"}-${m.type}`
  return m
}

/** Solid bits: chunks of masonry, splinters, shards. Lit and shadowed like the buildings. */
class Bits {
  readonly mesh: InstancedMesh
  readonly ring: Ring
  private attrs: BufferAttribute[]
  private start: Float32Array; private vel: Float32Array; private spin: Float32Array; private birth: Float32Array; private life: Float32Array; private size: Float32Array
  constructor(capacity: number, material: MeshStandardMaterial, flat: boolean, private clock: Clock) {
    this.ring = new Ring(capacity)
    const geo = new BoxGeometry(1, 1, 1)
    const f = (k: number) => new Float32Array(capacity * k)
    this.start = f(3); this.vel = f(3); this.spin = f(3); this.birth = f(1).fill(-1e9); this.life = f(1).fill(1); this.size = f(1)
    const add = (name: string, a: Float32Array, k: number) => { const b = new InstancedBufferAttribute(a, k); b.setUsage(DynamicDrawUsage); geo.setAttribute(name, b); return b }
    this.attrs = [add("iStart", this.start, 3), add("iVel", this.vel, 3), add("iSpin", this.spin, 3), add("iBirth", this.birth, 1), add("iLife", this.life, 1), add("iSize", this.size, 1)]
    this.mesh = new InstancedMesh(geo, bitMaterial(material, flat, clock), capacity)
    // The instance matrices stay as they are made (no move); the shader places each bit. Screen effects that redraw the
    // scene with a plain material of their own must leave these out, or they would see every bit at the middle.
    this.mesh.userData.movedByShader = true
    this.mesh.count = 0; this.mesh.frustumCulled = false
    this.mesh.castShadow = !flat
    if (!flat) this.mesh.customDepthMaterial = bitMaterial(new MeshDepthMaterial({ depthPacking: RGBADepthPacking }), flat, clock)
    this.mesh.setColorAt(capacity - 1, new Color(1, 1, 1))
    this.mesh.instanceColor!.setUsage(DynamicDrawUsage)
    this.attrs.push(this.mesh.instanceColor!)
  }
  spawn(x: number, y: number, z: number, vx: number, vy: number, vz: number, size: number, life: number, c: Color, rand: () => number, limit: number) {
    if (limit <= 0) return
    const i = this.ring.take(limit)
    this.start[i * 3] = x; this.start[i * 3 + 1] = y; this.start[i * 3 + 2] = z
    this.vel[i * 3] = vx; this.vel[i * 3 + 1] = vy; this.vel[i * 3 + 2] = vz
    this.spin[i * 3] = (rand() - 0.5) * 14; this.spin[i * 3 + 1] = (rand() - 0.5) * 14; this.spin[i * 3 + 2] = (rand() - 0.5) * 14
    this.birth[i] = this.clock.value; this.life[i] = life; this.size[i] = size
    this.ring.death[i] = this.clock.value + life
    this.mesh.setColorAt(i, c)
  }
  flush() { this.ring.flush(this.attrs); this.mesh.count = this.ring.used }
  clear() { this.ring.clear(); this.birth.fill(-1e9); this.attrs[3].clearUpdateRanges(); this.attrs[3].needsUpdate = true; this.mesh.count = 0 }
}

/** Colours of the bits and dust each material throws off. */
const CHUNK: Record<Mat, number> = { wood: 0x8a6440, stone: 0xb9ae96, brick: 0x8c3f2a, concrete: 0x9a978f, glass: 0xcfe3ea, steel: 0x3e444a }
const DUST: Record<Mat, number> = { wood: 0x9a8a72, stone: 0xc9bca2, brick: 0xb08a70, concrete: 0xbdb3a2, glass: 0xd9d4c8, steel: 0x8f8a82 }

/**
 * Room for each kind, made once at the largest size any setting uses (making them bigger mid-game would stall a frame),
 * and how many of that room each unit of the debris cap may fill.
 */
export const CAPACITY = { dust: 20000, smoke: 6000, sparks: 10000, flame: 6000, ember: 4000, chunks: 10000, shards: 7500 } as const
const PER_CAP = { dust: 8, smoke: 2.4, sparks: 4, flame: 2.4, ember: 1.6, chunks: 4, shards: 3 } as const

/** How many times more particles each throw makes at a given debris cap (1 at the lightest setting). */
export const throwScale = (cap: number) => cap <= 0 ? 0 : Math.min(6, Math.max(1, 1 + (cap - 300) / 450))

export interface FxSpawn { x: number; y: number; z: number }

export class Fx {
  private dust: Cloud; private smoke: Cloud; private sparks: Cloud; private flame: Cloud; private ember: Cloud; private chunks: Bits; private shards: Bits
  private c = new Color()
  private clock: Clock = { value: 0 }
  /** A light breeze from the sun's side that carries dust and smoke across the block. */
  private wind = { value: [0.35, 0, 0.55] }
  /** The most of each that may be alive, from the debris setting. */
  private cap = 300
  private scale = 1
  private share: number
  constructor(scene: Scene, private rand: () => number, reduced: boolean) {
    const puff = puffTexture()
    // With reduced motion asked for, a quarter of the particles.
    this.share = reduced ? 0.25 : 1
    const room = (k: keyof typeof CAPACITY) => Math.round(CAPACITY[k] * this.share)
    this.dust = new Cloud(room("dust"), puff, false, { drag: 0.3, gravity: 0, lift: 0.1, swirl: 0.35 }, this.clock, this.wind)
    this.smoke = new Cloud(room("smoke"), puff, false, { drag: 0.25, gravity: 0, lift: 0.9, swirl: 0.5 }, this.clock, this.wind)
    this.sparks = new Cloud(room("sparks"), puff, true, { drag: 0.6, gravity: 9.8, lift: 0, swirl: 0 }, this.clock, { value: [0, 0, 0] })
    this.flame = new Cloud(room("flame"), puff, true, { drag: 1.5, gravity: 0, lift: 4, swirl: 0.25 }, this.clock, { value: [0, 0, 0] })
    this.ember = new Cloud(room("ember"), puff, true, { drag: 0.4, gravity: -0.6, lift: 0, swirl: 0.6 }, this.clock, this.wind)
    this.chunks = new Bits(room("chunks"), new MeshStandardMaterial({ roughness: 0.9, metalness: 0 }), false, this.clock)
    this.shards = new Bits(room("shards"), new MeshStandardMaterial({ color: 0xffffff, roughness: 0.05, metalness: 0.6, transparent: true, opacity: 0.8 }), true, this.clock)
    scene.add(this.dust.points, this.smoke.points, this.sparks.points, this.flame.points, this.ember.points, this.chunks.mesh, this.shards.mesh)
  }
  /** Debris cap (from the load level or the Debris setting), and the screen height, which sets how big a puff looks. */
  setCap(cap: number, screenHeight: number) {
    this.cap = cap
    this.scale = throwScale(cap)
    for (const c of [this.dust, this.smoke, this.sparks, this.flame, this.ember]) c.setScale(screenHeight * 0.9)
  }
  private limit(k: keyof typeof CAPACITY) { return this.cap > 0 ? Math.round(Math.max(k === "flame" ? 1400 : k === "ember" ? 900 : k === "dust" ? 400 : 0, this.cap * PER_CAP[k]) * this.share) : 0 }
  /** How many to throw for a call that asks for `n` at the lightest setting. */
  private n(count: number) { return Math.round(count * this.scale) }

  /** A billow of dust: `size` metres across to start, growing as it drifts and settles. */
  dustCloud(at: FxSpawn, count: number, size: number, mat: Mat, spread = 1) {
    const lim = this.limit("dust")
    for (let k = 0, n = this.n(count); k < n; k++) {
      const a = this.rand() * Math.PI * 2, r = this.rand() * spread
      this.c.setHex(DUST[mat]).multiplyScalar(0.8 + this.rand() * 0.35)
      this.dust.spawn(at.x + Math.cos(a) * r, at.y + this.rand() * spread * 0.5, at.z + Math.sin(a) * r, Math.cos(a) * (0.6 + this.rand() * 1.6) * spread, 0.3 + this.rand() * 1.4, Math.sin(a) * (0.6 + this.rand() * 1.6) * spread,
        6 + this.rand() * 8, size * (0.6 + this.rand() * 0.8), 3.2, 0.5, this.c, lim, this.rand())
    }
  }
  /** The rolling wall of dust when a floor or a wall lands: low, thick, and spreading out along the ground. */
  surge(at: FxSpawn, count: number, mat: Mat, speed: number) {
    const lim = this.limit("dust")
    for (let k = 0, n = this.n(count); k < n; k++) {
      const a = (k / n) * Math.PI * 2 + this.rand() * 0.4, sp = speed * (0.6 + this.rand() * 0.6)
      this.c.setHex(DUST[mat]).multiplyScalar(0.78 + this.rand() * 0.3)
      this.dust.spawn(at.x + Math.cos(a), 0.6 + this.rand() * 1.4, at.z + Math.sin(a), Math.cos(a) * sp, 0.2 + this.rand() * 0.8, Math.sin(a) * sp,
        8 + this.rand() * 8, 2 + this.rand() * 1.5, 3.5, 0.55, this.c, lim, this.rand())
    }
  }
  /** Dust sifting down from a joint that's about to go. */
  trickle(at: FxSpawn, mat: Mat) {
    this.c.setHex(DUST[mat])
    for (let k = 0, n = this.n(3); k < n; k++) this.dust.spawn(at.x + (this.rand() - 0.5), at.y, at.z + (this.rand() - 0.5), 0, -0.6 - this.rand(), 0, 1.6, 0.25, 1.5, 0.5, this.c, this.limit("dust"), this.rand())
  }
  smokePlume(at: FxSpawn, count: number) {
    const lim = this.limit("smoke")
    for (let k = 0, n = this.n(count); k < n; k++) {
      const g = 0.16 + this.rand() * 0.14
      this.c.setRGB(g, g * 0.97, g * 0.93)
      this.smoke.spawn(at.x + (this.rand() - 0.5) * 1.5, at.y + this.rand(), at.z + (this.rand() - 0.5) * 1.5, (this.rand() - 0.5) * 1.5, 1 + this.rand() * 2.5, (this.rand() - 0.5) * 1.5,
        4 + this.rand() * 4, 1.2 + this.rand(), 2.2, 0.55, this.c, lim, this.rand())
    }
  }
  /** The fireball of a charge: a quick bright ball that rolls upward, then flames licking at the foot for a moment. */
  fireball(at: FxSpawn, count: number) {
    const lim = this.limit("flame")
    for (let k = 0, n = this.n(count); k < n; k++) {
      const a = this.rand() * Math.PI * 2, r = this.rand(), early = k < n / 2
      this.c.setRGB(1, 0.45 + this.rand() * 0.35, 0.12 + this.rand() * 0.15).multiplyScalar(early ? 1.4 : 0.9)
      this.flame.spawn(at.x + Math.cos(a) * r * 0.6, at.y + this.rand() * 0.5, at.z + Math.sin(a) * r * 0.6, Math.cos(a) * r * (early ? 6 : 1), (early ? 2 : 0.5) + this.rand() * 2, Math.sin(a) * r * (early ? 6 : 1),
        early ? 0.35 + this.rand() * 0.3 : 0.8 + this.rand() * 1.6, early ? 2.2 : 0.9, early ? 1.4 : 0.6, 0.9, this.c, lim, this.rand())
    }
  }
  /** Flames licking up from burning timber; `heat` (0 to 1) makes them taller and brighter. */
  flames(at: FxSpawn, count: number, heat: number) {
    const lim = this.limit("flame")
    for (let k = 0, n = this.n(count); k < n; k++) {
      this.c.setRGB(1, 0.38 + this.rand() * 0.3, 0.08 + this.rand() * 0.1).multiplyScalar(0.7 + heat * 0.6)
      this.flame.spawn(at.x + (this.rand() - 0.5) * 0.8, at.y, at.z + (this.rand() - 0.5) * 0.8, (this.rand() - 0.5) * 0.4, 0.8 + heat * 1.6, (this.rand() - 0.5) * 0.4,
        0.5 + this.rand() * 0.6, 0.45 + heat * 0.5, 0.8, 0.85, this.c, lim, this.rand())
    }
  }
  /** Embers: sparks that drift up and away on the heat and glow for a few seconds. */
  embers(at: FxSpawn, count: number) {
    const lim = this.limit("ember")
    for (let k = 0, n = this.n(count); k < n; k++) {
      this.c.setRGB(1, 0.45 + this.rand() * 0.25, 0.1)
      this.ember.spawn(at.x + (this.rand() - 0.5) * 0.6, at.y, at.z + (this.rand() - 0.5) * 0.6, (this.rand() - 0.5) * 1.6, 1.2 + this.rand() * 2, (this.rand() - 0.5) * 1.6,
        2 + this.rand() * 3, 0.06, -0.3, 1, this.c, lim, this.rand())
    }
  }
  sparkBurst(at: FxSpawn, count: number, speed = 9) {
    const lim = this.limit("sparks")
    for (let k = 0, n = this.n(count); k < n; k++) {
      const a = this.rand() * Math.PI * 2, up = this.rand() * 0.9 + 0.1, sp = speed * (0.4 + this.rand())
      this.c.setRGB(1, 0.55 + this.rand() * 0.35, 0.18 + this.rand() * 0.2)
      this.sparks.spawn(at.x, at.y, at.z, Math.cos(a) * sp * (1 - up * 0.5), up * sp, Math.sin(a) * sp * (1 - up * 0.5), 0.35 + this.rand() * 0.6, 0.09, -0.6, 1, this.c, lim, this.rand())
    }
  }
  /**
   * An electric arc where a live cable rips or a transformer goes: a burst of fast blue-white sparks and a white-hot
   * core that is gone in a blink.
   */
  arc(at: FxSpawn, count: number) {
    const lim = this.limit("sparks")
    for (let k = 0, n = this.n(count); k < n; k++) {
      const a = this.rand() * Math.PI * 2, up = this.rand() * 1.2 - 0.2, sp = 4 + this.rand() * 9
      const w = 0.7 + this.rand() * 0.3
      this.c.setRGB(0.7 * w, 0.85 * w, 1).multiplyScalar(1.6)
      this.sparks.spawn(at.x, at.y, at.z, Math.cos(a) * sp, up * sp, Math.sin(a) * sp, 0.15 + this.rand() * 0.45, 0.07, -0.6, 1, this.c, lim, this.rand())
    }
    const flim = this.limit("flame")
    for (let k = 0; k < Math.max(2, Math.round(count / 10)); k++) {
      this.c.setRGB(0.85, 0.92, 1).multiplyScalar(2)
      this.flame.spawn(at.x + (this.rand() - 0.5) * 0.3, at.y + (this.rand() - 0.5) * 0.3, at.z + (this.rand() - 0.5) * 0.3, 0, 0, 0, 0.08 + this.rand() * 0.08, 0.5 + count / 200, 0.4, 1, this.c, flim, this.rand())
    }
  }
  chunkBurst(at: FxSpawn, count: number, mat: Mat, size: number, speed = 6) {
    const lim = this.limit("chunks")
    for (let k = 0, n = this.n(count); k < n; k++) {
      const a = this.rand() * Math.PI * 2, up = this.rand() * 0.8 + 0.2, sp = speed * (0.3 + this.rand())
      this.c.setHex(CHUNK[mat]).multiplyScalar(0.75 + this.rand() * 0.4)
      this.chunks.spawn(at.x, at.y, at.z, Math.cos(a) * sp, up * sp, Math.sin(a) * sp, size * (0.4 + this.rand() * 0.8), 2.5 + this.rand() * 3, this.c, this.rand, lim)
    }
  }
  shatter(at: FxSpawn, count: number, spread: number) {
    const lim = this.limit("shards")
    for (let k = 0, n = this.n(count); k < n; k++) {
      const a = this.rand() * Math.PI * 2, sp = 1.5 + this.rand() * 4
      this.c.setRGB(0.75 + this.rand() * 0.2, 0.88 + this.rand() * 0.1, 0.95)
      this.shards.spawn(at.x + (this.rand() - 0.5) * spread, at.y + (this.rand() - 0.5) * spread, at.z + (this.rand() - 0.5) * spread, Math.cos(a) * sp, this.rand() * 3, Math.sin(a) * sp, 0.12 + this.rand() * 0.25, 2 + this.rand() * 2, this.c, this.rand, lim)
    }
  }
  /** Moves the clock on and sends what was thrown since last frame. */
  step(dt: number) {
    this.clock.value += dt
    for (const p of this.all()) p.flush()
  }
  /**
   * Draws one of each kind (dead, so out of sight) while `on`, so their shaders are built during the warm-up and not
   * at the first blast.
   */
  warmUp(on: boolean) {
    for (const c of [this.dust, this.smoke, this.sparks, this.flame, this.ember]) c.points.geometry.setDrawRange(0, on ? 1 : c.ring.used)
    for (const b of [this.chunks, this.shards]) b.mesh.count = on ? 1 : b.ring.used
  }
  /** How much is in the air, for the HUD. */
  count() { let n = 0; for (const p of this.all()) n += p.ring.alive(this.clock.value); return n }
  clear() { for (const p of this.all()) p.clear() }
  private all() { return [this.dust, this.smoke, this.sparks, this.flame, this.ember, this.chunks, this.shards] }
}
