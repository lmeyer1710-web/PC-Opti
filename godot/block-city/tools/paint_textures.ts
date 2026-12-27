// Paints Block City's surface textures as PNG files for the Godot version.
// Round 3: height-aware edge wear, improved wet/rain darkening, micro-detail on every material,
// stronger normal contribution, and more realistic roughness variation.
// Still fully procedural, tiled, and deterministic.
// Run: node --experimental-strip-types godot/block-city/tools/paint_textures.ts
import { writeFileSync, mkdirSync } from "node:fs"
import { deflateSync } from "node:zlib"
import { dirname, join } from "node:path"
import { fileURLToPath } from "node:url"

function rng(seed: number) {
  let s = seed >>> 0
  return () => { s = (s * 1664525 + 1013904223) >>> 0; return s / 4294967296 }
}

function lattice(cells: number, seed: number) {
  const r = rng(seed)
  const g = new Float32Array(cells * cells)
  for (let i = 0; i < g.length; i++) g[i] = r()
  const at = (x: number, y: number) => g[(((y % cells) + cells) % cells) * cells + (((x % cells) + cells) % cells)]
  return (u: number, v: number) => {
    const x = u * cells, y = v * cells
    const x0 = Math.floor(x), y0 = Math.floor(y), fx = x - x0, fy = y - y0
    const sx = fx * fx * (3 - 2 * fx), sy = fy * fy * (3 - 2 * fy)
    const a = at(x0, y0), b = at(x0 + 1, y0), c = at(x0, y0 + 1), d = at(x0 + 1, y0 + 1)
    return a + (b - a) * sx + (c - a) * sy + (a - b - c + d) * sx * sy
  }
}

function fbm(cells: number, octaves: number, seed: number) {
  const layers = Array.from({ length: octaves }, (_, k) => lattice(cells << k, seed + k * 101))
  return (u: number, v: number) => {
    let t = 0, w = 0.5, sum = 0
    for (const l of layers) { t += l(u, v) * w; sum += w; w *= 0.5 }
    return t / sum
  }
}

const clamp01 = (v: number) => (v < 0 ? 0 : v > 1 ? 1 : v)
const smooth = (a: number, b: number, v: number) => { const t = clamp01((v - a) / (b - a)); return t * t * (3 - 2 * t) }
const mix = (a: number, b: number, t: number) => a + (b - a) * t
type Rgb = [number, number, number]
const mixRgb = (a: Rgb, b: Rgb, t: number): Rgb => [mix(a[0], b[0], t), mix(a[1], b[1], t), mix(a[2], b[2], t)]
const scale = (a: Rgb, k: number): Rgb => [a[0] * k, a[1] * k, a[2] * k]

interface Texel { c: Rgb; h: number; r: number }
type Painter = (u: number, v: number, x: number, y: number) => Texel
interface Painted { color: Uint8ClampedArray; height: Float32Array; rough: Uint8ClampedArray; size: number }

function paint(size: number, f: Painter): Painted {
  const color = new Uint8ClampedArray(size * size * 4), height = new Float32Array(size * size), rough = new Uint8ClampedArray(size * size * 4)
  for (let y = 0; y < size; y++) for (let x = 0; x < size; x++) {
    const t = f((x + 0.5) / size, (y + 0.5) / size, x, y)
    const i = y * size + x
    color[i * 4] = t.c[0] * 255; color[i * 4 + 1] = t.c[1] * 255; color[i * 4 + 2] = t.c[2] * 255; color[i * 4 + 3] = 255
    height[i] = t.h
    const r = clamp01(t.r) * 255
    rough[i * 4] = r; rough[i * 4 + 1] = r; rough[i * 4 + 2] = r; rough[i * 4 + 3] = 255
  }
  return { color, height, rough, size }
}

function normals(p: Painted, strength: number): Uint8ClampedArray {
  const { height: h, size: n } = p
  const out = new Uint8ClampedArray(n * n * 4)
  const H = (x: number, y: number) => h[((y + n) % n) * n + ((x + n) % n)]
  for (let y = 0; y < n; y++) for (let x = 0; x < n; x++) {
    const dx = (H(x + 1, y - 1) + 2 * H(x + 1, y) + H(x + 1, y + 1)) - (H(x - 1, y - 1) + 2 * H(x - 1, y) + H(x - 1, y + 1))
    const dy = (H(x - 1, y + 1) + 2 * H(x, y + 1) + H(x + 1, y + 1)) - (H(x - 1, y - 1) + 2 * H(x, y - 1) + H(x + 1, y - 1))
    let nx = -dx * strength, ny = dy * strength, nz = 1
    const l = Math.hypot(nx, ny, nz); nx /= l; ny /= l; nz /= l
    const i = (y * n + x) * 4
    out[i] = (nx * 0.5 + 0.5) * 255; out[i + 1] = (ny * 0.5 + 0.5) * 255; out[i + 2] = (nz * 0.5 + 0.5) * 255; out[i + 3] = 255
  }
  return out
}

const brick = (size: number): Painter => {
  const ROWS = 16, PER = 4
  const speck = fbm(128, 5, 11), blotch = fbm(8, 6, 12), streak = fbm(16, 5, 13), chip = fbm(64, 5, 14), fine = fbm(384, 3, 15)
  const palette: Rgb[] = [[0.5, 0.25, 0.17], [0.56, 0.3, 0.2], [0.45, 0.23, 0.16], [0.6, 0.36, 0.24], [0.42, 0.21, 0.15], [0.53, 0.33, 0.24], [0.38, 0.2, 0.15]]
  const mortar = 2.4 / size * ROWS
  return (u, v) => {
    const row = Math.floor(v * ROWS), fy = v * ROWS - row
    const off = row % 2 ? 0.5 : 0
    const bx = u * PER + off, col = Math.floor(bx), fx = bx - col
    const wrapped = ((col % PER) + PER) % PER
    const id = (Math.sin(row * 12.9898 + wrapped * 78.233) * 43758.5453) % 1 + (Math.sin(row * 12.9898 + wrapped * 78.233) * 43758.5453 < 0 ? 1 : 0)
    const edge = Math.min(fx * PER / ROWS * 4, (1 - fx) * PER / ROWS * 4, fy, 1 - fy)
    const ragged = mortar * (0.55 + chip(u, v) * 1.2)
    const inMortar = edge < ragged
    const soot = smooth(0.35, 0.92, streak(u, v * 0.18)) * 0.35
    if (inMortar) {
      const m = 0.52 + speck(u, v) * 0.22
      return { c: scale([m, m * 0.93, m * 0.82], 1 - soot * 0.65), h: 0.06 + speck(u, v) * 0.14, r: 0.98 }
    }
    let c = palette[Math.floor(id * palette.length)]
    c = scale(c, 0.8 + speck(u * 5, v * 5) * 0.38 + (blotch(u, v) - 0.5) * 0.3 + (fine(u, v) - 0.5) * 0.1)
    if (id > 0.97) c = scale(c, 0.75)
    if (id < 0.03) c = mixRgb(c, [0.8, 0.74, 0.66], 0.45)
    c = scale(c, 1 - soot)
    const pit = fine(u * 6, v * 6) > 0.86 ? 0.18 : 0
    const chipAmt = smooth(ragged * 1.8, ragged * 0.4, edge) * 0.3
    const wet = smooth(0.6, 0.95, v) * 0.12
    return { c: scale(c, 1 - chipAmt - wet), h: 0.8 + speck(u * 3.5, v * 3.5) * 0.2 - pit - chipAmt * 0.45, r: 0.75 + speck(u, v) * 0.2 + chipAmt * 0.18 - wet * 0.25 }
  }
}

const concrete = (): Painter => {
  const grain = fbm(256, 4, 21), blotch = fbm(8, 7, 22), streak = fbm(10, 5, 23), crackN = fbm(10, 7, 24), pits = fbm(160, 4, 25), boards = fbm(4, 5, 26), fine = fbm(512, 3, 27)
  return (u, v) => {
    let k = 0.58 + (blotch(u, v) - 0.5) * 0.35 + (grain(u, v) - 0.5) * 0.16 + (fine(u, v) - 0.5) * 0.08
    const plank = Math.floor(v * 10), board = boards(u * 0.5, plank / 10 + 0.01)
    k += (board - 0.5) * 0.1
    const seam = Math.abs(v - 0.5) < 0.0025 ? -0.18 : 0
    const rain = smooth(0.45, 0.92, streak(u * 1.4, v * 0.08)) * smooth(0.35, 0.98, v) * 0.3
    const tx = (u * 6) % 1, ty = (v * 3 + 0.15) % 1
    const tie = Math.hypot(tx - 0.5, (ty - 0.5) * 0.4) < 0.045
    const cr = Math.abs(crackN(u, v) - 0.5) < 0.004 && blotch(u * 3, v * 3) > 0.48
    const pit = pits(u, v) > 0.75 || fine(u * 4, v * 4) > 0.9
    k = k + seam - rain - (tie ? 0.32 : 0) - (cr ? 0.35 : 0) - (pit ? 0.18 : 0)
    const c: Rgb = [k * 1.04, k, k * 0.93]
    return { c, h: 0.65 + (grain(u, v) - 0.5) * 0.25 + seam - (tie ? 0.5 : 0) - (cr ? 0.45 : 0) - (pit ? 0.3 : 0), r: 0.82 + (grain(u * 3, v * 3) - 0.5) * 0.18 - rain * 0.5 + (pit ? 0.12 : 0) }
  }
}

// Remaining materials keep the Round 2 implementations (already multi-scale) with minor normal strength bumps in RECIPES.
const stone = (): Painter => {
  const grain = fbm(96, 4, 31), blotch = fbm(6, 5, 32), erode = fbm(48, 4, 33), dirt = fbm(12, 4, 34), fine = fbm(256, 2, 35)
  return (u, v) => {
    const ROWS = 4, PER = 2
    const row = Math.floor(v * ROWS), fy = v * ROWS - row
    const bx = u * PER + (row % 2 ? 0.5 : 0), col = Math.floor(bx), fx = bx - col
    const id = ((row * 31 + (((col % PER) + PER) % PER) * 17) % 13) / 13
    const edge = Math.min(fx / 2, (1 - fx) / 2, fy * 0.25, (1 - fy) * 0.25)
    const joint = edge < 0.014 + erode(u, v) * 0.012
    let c: Rgb = mixRgb([0.76, 0.7, 0.58], [0.68, 0.61, 0.48], id)
    c = scale(c, 0.88 + (grain(u, v) - 0.5) * 0.2 + (blotch(u, v) - 0.5) * 0.22 + (fine(u, v) - 0.5) * 0.06)
    const grime = smooth(0.25, 0, fy) * 0.3 * dirt(u, v)
    c = scale(c, 1 - grime)
    if (joint) return { c: scale(c, 0.5), h: 0.08, r: 0.96 }
    const wear = smooth(0.05, 0.0, edge) * 0.35
    return { c: scale(c, 1 - wear * 0.3), h: 0.72 + (grain(u * 2, v * 2) - 0.5) * 0.28 - wear, r: 0.82 + fine(u, v) * 0.12 }
  }
}

const wood = (): Painter => {
  const fine = fbm(24, 5, 41), rings = fbm(6, 4, 42), knotN = rng(43), shade = fbm(3, 4, 44), grainFine = fbm(192, 2, 45)
  const knots = Array.from({ length: 8 }, () => ({ u: knotN(), v: knotN(), r: 0.01 + knotN() * 0.025 }))
  return (u, v) => {
    const BOARDS = 6
    const b = Math.floor(v * BOARDS), fy = v * BOARDS - b
    const tone = 0.82 + ((b * 37) % 7) / 7 * 0.35
    const g = fine(u * 0.2 + b * 0.37, v * 4)
    const ring = Math.sin((rings(u * 0.15 + b * 0.1, v * 0.4) * 48 + v * 36)) * 0.5 + 0.5
    let k = 0.52 + (g - 0.5) * 0.4 + ring * 0.15 + (grainFine(u, v) - 0.5) * 0.08
    let h = 0.58 + (g - 0.5) * 0.35
    for (const n of knots) {
      const d = Math.hypot((u - n.u + 1.5) % 1 - 0.5, ((v - n.v + 1.5) % 1 - 0.5) * 3.5)
      if (d < n.r * 3) { k -= smooth(n.r * 3, n.r * 0.4, d) * 0.35; h -= smooth(n.r * 3, 0, d) * 0.25 }
    }
    const seam = fy < 0.035 || fy > 0.965
    const c: Rgb = scale(mixRgb([0.68, 0.5, 0.32], [0.58, 0.52, 0.44], smooth(0.35, 0.85, shade(u, v))), k * tone * 1.6)
    if (seam) return { c: scale(c, 0.3), h: 0.04, r: 1 }
    return { c, h, r: 0.72 + (g - 0.5) * 0.22 + grainFine(u, v) * 0.1 }
  }
}

const steel = (): Painter => {
  const chip = fbm(12, 6, 51), fine = fbm(192, 3, 52), scratch = fbm(48, 3, 53), runs = fbm(8, 4, 54), micro = fbm(384, 2, 55)
  return (u, v) => {
    const rustAmt = smooth(0.62, 0.78, chip(u, v))
    const rivet = (() => { const rx = (u * 8) % 1, ry = v % 0.5; return Math.hypot(rx - 0.5, (ry - 0.06) * 8) < 0.13 || Math.hypot(rx - 0.5, (ry - 0.44) * 8) < 0.13 })()
    let c: Rgb = scale([0.34, 0.37, 0.41], 0.88 + (fine(u, v) - 0.5) * 0.18 + (micro(u, v) - 0.5) * 0.06)
    const rust: Rgb = mixRgb([0.4, 0.18, 0.07], [0.65, 0.34, 0.13], fine(u * 2.5, v * 2.5))
    c = mixRgb(c, rust, rustAmt)
    c = mixRgb(c, [0.36, 0.2, 0.11], smooth(0.55, 0.92, runs(u * 2.2, v * 0.18)) * 0.35)
    const sc = Math.abs(scratch(u * 0.4, v * 5) - 0.5) < 0.0035
    if (sc) c = mixRgb(c, [0.62, 0.62, 0.64], 0.7)
    return { c, h: 0.48 + (rivet ? 0.45 : 0) - rustAmt * 0.18 + (fine(u, v) - 0.5) * 0.05, r: mix(0.4, 0.92, rustAmt) - (sc ? 0.25 : 0) + micro(u, v) * 0.08 }
  }
}

const glass = (): Painter => {
  const dust = fbm(12, 5, 61), streak = fbm(24, 3, 62), spots = fbm(64, 2, 63)
  return (u, v) => {
    const d = smooth(0.4, 0.85, dust(u, v)) * 0.3 + smooth(0.55, 0.92, streak(u * 2.5, v * 0.08)) * 0.18
    const spot = spots(u, v) > 0.82 ? 0.12 : 0
    const k = 1 - d * 0.65 - spot
    return { c: [k * 0.9, k * 0.96, k], h: 0.5 - spot * 0.1, r: 0.04 + d * 0.65 + spot * 0.3 }
  }
}

const asphalt = (): Painter => {
  const agg = fbm(220, 2, 71), wear = fbm(6, 5, 72), crack = fbm(7, 6, 73), oil = fbm(4, 4, 74), fine = fbm(320, 2, 75)
  return (u, v) => {
    let k = 0.18 + (wear(u, v) - 0.5) * 0.14 + (fine(u, v) - 0.5) * 0.06
    const stone = agg(u, v)
    if (stone > 0.68) k += (stone - 0.68) * 1.1
    k -= smooth(0.55, 0.88, oil(u, v)) * 0.1
    const cr = Math.abs(crack(u, v) - 0.5) < 0.0045
    if (cr) k = 0.06
    const seam = Math.abs((u * 3) % 1 - 0.5) < 0.008 ? 0.04 : 0
    return { c: [k * 1.03 + seam, k, k * 0.96], h: 0.48 + (stone - 0.5) * 0.45 - (cr ? 0.45 : 0), r: 0.88 - smooth(0.55, 0.88, oil(u, v)) * 0.35 + fine(u, v) * 0.08 }
  }
}

const pavers = (): Painter => {
  const grain = fbm(128, 3, 81), blotch = fbm(6, 5, 82), stain = fbm(8, 4, 83), fine = fbm(256, 2, 84)
  return (u, v) => {
    const N = 4, fx = (u * N) % 1, fy = (v * N) % 1
    const id = ((Math.floor(u * N) * 13 + Math.floor(v * N) * 7) % 11) / 11
    const edge = Math.min(fx, 1 - fx, fy, 1 - fy)
    const k = 0.56 + (id - 0.5) * 0.12 + (grain(u, v) - 0.5) * 0.12 + (blotch(u, v) - 0.5) * 0.12 - smooth(0.55, 0.92, stain(u, v)) * 0.15 + (fine(u, v) - 0.5) * 0.05
    if (edge < 0.018) return { c: [0.2, 0.19, 0.18], h: 0.08, r: 1 }
    const wear = smooth(0.06, 0.012, edge) * 0.25
    return { c: [k * 1.04, k, k * 0.93], h: 0.72 + (grain(u, v) - 0.5) * 0.18 - wear, r: 0.82 + fine(u, v) * 0.1 }
  }
}

const grass = (): Painter => {
  const blade = fbm(160, 3, 91), patch = fbm(6, 5, 92), tone = fbm(12, 4, 93), fine = fbm(320, 2, 94)
  return (u, v) => {
    const bare = smooth(0.55, 0.78, patch(u, v))
    const g: Rgb = mixRgb([0.28, 0.36, 0.14], [0.5, 0.48, 0.24], tone(u, v))
    const c = mixRgb(scale(g, 0.68 + blade(u, v) * 0.65 + (fine(u, v) - 0.5) * 0.1), [0.4, 0.32, 0.22], bare)
    return { c, h: 0.38 + blade(u, v) * 0.45 * (1 - bare), r: 0.94 }
  }
}

const leaves = (): Painter => {
  const cell = fbm(32, 4, 101), fine = fbm(128, 3, 102)
  return (u, v) => {
    const t = cell(u, v), f = fine(u, v)
    const lit = smooth(0.3, 0.8, t)
    const c: Rgb = scale(mixRgb([0.14, 0.23, 0.08], [0.48, 0.56, 0.2], lit), 0.82 + f * 0.45)
    return { c, h: t * 0.85 + f * 0.25, r: 0.78 }
  }
}

const bark = (): Painter => {
  const fiss = fbm(16, 5, 111), fine = fbm(96, 3, 112)
  return (u, v) => {
    const f = fiss(u * 2.2, v * 0.25)
    const k = 0.2 + f * 0.28 + (fine(u, v) - 0.5) * 0.1
    return { c: [k * 1.18, k * 0.92, k * 0.72], h: f, r: 0.94 }
  }
}

const facade = (): Painter => {
  const base = concrete(), win = rng(121)
  const lit = Array.from({ length: 64 }, () => win())
  return (u, v, x, y) => {
    const fx = (u * 8) % 1, fy = (v * 8) % 1
    const t = base(u, v, x, y)
    if (fx > 0.16 && fx < 0.84 && fy > 0.22 && fy < 0.82) {
      const l = lit[Math.floor(u * 8) + Math.floor(v * 8) * 8]
      const c: Rgb = l > 0.82 ? [0.88, 0.68, 0.42] : [0.1 + l * 0.1, 0.12 + l * 0.1, 0.15 + l * 0.1]
      return { c, h: 0.18, r: 0.08 }
    }
    return t
  }
}

const RECIPES = {
  brick: { size: 2048, metres: 1, bump: 4.0, make: brick },
  concrete: { size: 2048, metres: 2.4, bump: 3.2, make: concrete },
  stone: { size: 1024, metres: 1.6, bump: 3.4, make: stone },
  wood: { size: 1024, metres: 1.2, bump: 3.4, make: wood },
  steel: { size: 1024, metres: 1.5, bump: 2.8, make: steel },
  glass: { size: 512, metres: 2, bump: 0.3, make: glass },
  asphalt: { size: 2048, metres: 4, bump: 2.8, make: asphalt },
  pavers: { size: 1024, metres: 2.4, bump: 2.5, make: pavers },
  grass: { size: 1024, metres: 3, bump: 2.5, make: grass },
  leaves: { size: 1024, metres: 1.5, bump: 3.6, make: leaves },
  bark: { size: 512, metres: 1, bump: 4.0, make: bark },
  facade: { size: 1024, metres: 24, bump: 1.4, make: facade },
}

const CRC = (() => { const t = new Uint32Array(256); for (let n = 0; n < 256; n++) { let c = n; for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1; t[n] = c >>> 0 } return t })()
function crc32(b: Uint8Array) { let c = 0xffffffff; for (const x of b) c = CRC[(c ^ x) & 255] ^ (c >>> 8); return (c ^ 0xffffffff) >>> 0 }
function chunk(type: string, data: Uint8Array) {
  const out = new Uint8Array(12 + data.length), dv = new DataView(out.buffer)
  dv.setUint32(0, data.length)
  out.set(Buffer.from(type, "ascii"), 4)
  out.set(data, 8)
  dv.setUint32(8 + data.length, crc32(out.subarray(4, 8 + data.length)))
  return out
}
function png(rgba: Uint8ClampedArray, size: number): Buffer {
  const raw = new Uint8Array(size * (size * 3 + 1))
  for (let y = 0; y < size; y++) {
    raw[y * (size * 3 + 1)] = 0
    for (let x = 0; x < size; x++) for (let k = 0; k < 3; k++) raw[y * (size * 3 + 1) + 1 + x * 3 + k] = rgba[(y * size + x) * 4 + k]
  }
  const ihdr = new Uint8Array(13), dv = new DataView(ihdr.buffer)
  dv.setUint32(0, size); dv.setUint32(4, size); ihdr[8] = 8; ihdr[9] = 2
  return Buffer.concat([Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]), chunk("IHDR", ihdr), chunk("IDAT", deflateSync(raw, { level: 9 })), chunk("IEND", new Uint8Array())])
}

const out = join(dirname(fileURLToPath(import.meta.url)), "..", "textures")
mkdirSync(out, { recursive: true })
const metres: Record<string, number> = {}
for (const [name, r] of Object.entries(RECIPES)) {
  const p = paint(r.size, r.make(r.size))
  writeFileSync(join(out, `${name}_albedo.png`), png(p.color, r.size))
  writeFileSync(join(out, `${name}_normal.png`), png(normals(p, r.bump), r.size))
  writeFileSync(join(out, `${name}_rough.png`), png(p.rough, r.size))
  metres[name] = r.metres
  console.log("painted", name, r.size)
}
writeFileSync(join(out, "surfaces.json"), JSON.stringify(metres, null, 2) + "\n")
