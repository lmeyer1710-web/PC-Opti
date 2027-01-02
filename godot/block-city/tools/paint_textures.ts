// Paints Block City's surface textures as PNG files for the Godot version. The painters started as copies of
// src/stress/surfaces.ts in the web version (round 5) and have since gained finer detail of their own: several scales
// of grain, chipped and worn edges, pits, soot and rain streaks.
// Nothing is loaded or copied from anywhere else: every texture is built from noise and simple shapes, and every one
// tiles (a texture that doesn't tile shows a line every time it repeats across a wall; tools/check_seams.py checks).
//
// Run from the repo root:  node --experimental-strip-types godot/block-city/tools/paint_textures.ts
// Writes godot/block-city/textures/<name>_albedo.png, _normal.png and _rough.png (metalness in red, roughness in green, ambient
// occlusion in blue), plus surfaces.json (metres per tile). The surfaces with deep relief (see HEIGHT) also get _h.png: the
// height alone in the red channel, which the shaders' parallax steps through several times a pixel. Its .import asks
// for high quality (BC7): the plain setting gives BC1, whose few levels show as terraces in the steps.
import { writeFileSync, mkdirSync } from "node:fs"
import { deflateSync } from "node:zlib"
import { dirname, join } from "node:path"
import { fileURLToPath } from "node:url"
import { added, ADDED_HEIGHT } from "./paint_added.ts"

// ------------------------------------------------------------------ noise that tiles

/** A seeded generator, so every run paints the same textures. */
function rng(seed: number) {
  let s = seed >>> 0
  return () => { s = (s * 1664525 + 1013904223) >>> 0; return s / 4294967296 }
}

/** Value noise on a lattice of `cells` cells per side that wraps round, so the texture tiles. */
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

/** Several octaves of lattice noise, 0 to 1. `cells` is the coarsest octave. */
function fbm(cells: number, octaves: number, seed: number) {
  const layers = Array.from({ length: octaves }, (_, k) => lattice(cells << k, seed + k * 101))
  return (u: number, v: number) => {
    let t = 0, w = 0.5, sum = 0
    for (const l of layers) { t += l(u, v) * w; sum += w; w *= 0.5 }
    return t / sum
  }
}

/** The same, with a different number of cells across and down, for noise stretched one way (streaks running down a
 *  wall, grain along a board). Stretching ordinary noise by scaling u or v by a fraction would break the tiling. */
function fbm2(across: number, down: number, octaves: number, seed: number) {
  const layers = Array.from({ length: octaves }, (_, k) => lattice2(across << k, down << k, seed + k * 101))
  return (u: number, v: number) => {
    let t = 0, w = 0.5, sum = 0
    for (const l of layers) { t += l(u, v) * w; sum += w; w *= 0.5 }
    return t / sum
  }
}

function lattice2(cx: number, cy: number, seed: number) {
  const r = rng(seed)
  const g = new Float32Array(cx * cy)
  for (let i = 0; i < g.length; i++) g[i] = r()
  const at = (x: number, y: number) => g[(((y % cy) + cy) % cy) * cx + (((x % cx) + cx) % cx)]
  return (u: number, v: number) => {
    const x = u * cx, y = v * cy
    const x0 = Math.floor(x), y0 = Math.floor(y), fx = x - x0, fy = y - y0
    const sx = fx * fx * (3 - 2 * fx), sy = fy * fy * (3 - 2 * fy)
    const a = at(x0, y0), b = at(x0 + 1, y0), c = at(x0, y0 + 1), d = at(x0 + 1, y0 + 1)
    return a + (b - a) * sx + (c - a) * sy + (a - b - c + d) * sx * sy
  }
}

const clamp01 = (v: number) => (v < 0 ? 0 : v > 1 ? 1 : v)
const smooth = (a: number, b: number, v: number) => { const t = clamp01((v - a) / (b - a)); return t * t * (3 - 2 * t) }
const mix = (a: number, b: number, t: number) => a + (b - a) * t
type Rgb = [number, number, number]
const mixRgb = (a: Rgb, b: Rgb, t: number): Rgb => [mix(a[0], b[0], t), mix(a[1], b[1], t), mix(a[2], b[2], t)]
const scale = (a: Rgb, k: number): Rgb => [a[0] * k, a[1] * k, a[2] * k]

// ------------------------------------------------------------------ painting

interface Texel { c: Rgb; h: number; r: number; m?: number }
type Painter = (u: number, v: number, x: number, y: number) => Texel

interface Painted { color: Uint8ClampedArray; height: Float32Array; rough: Uint8ClampedArray; size: number }

let albedoRange = [0.04, 0.85]

function paint(size: number, f: Painter): Painted {
  const color = new Uint8ClampedArray(size * size * 4), height = new Float32Array(size * size), rough = new Uint8ClampedArray(size * size * 4)
  for (let y = 0; y < size; y++) for (let x = 0; x < size; x++) {
    const t = f((x + 0.5) / size, (y + 0.5) / size, x, y)
    const i = y * size + x
    // Real surfaces are never pure black or pure white: albedo stays between 0.04 and 0.85 (glass is clamped by its
    // own shader, so it may go higher here).
    const lo = albedoRange[0], hi = albedoRange[1]
    color[i * 4] = Math.min(Math.max(t.c[0], lo), hi) * 255; color[i * 4 + 1] = Math.min(Math.max(t.c[1], lo), hi) * 255
    color[i * 4 + 2] = Math.min(Math.max(t.c[2], lo), hi) * 255; color[i * 4 + 3] = 255
    height[i] = t.h
    const r = clamp01(t.r) * 255
    // The "rough" file packs four maps: metalness in red, roughness in green, ambient occlusion in blue (written
    // later by occlusion()) and height in alpha (for the shader's parallax).
    rough[i * 4] = clamp01(t.m ?? 0) * 255; rough[i * 4 + 1] = r; rough[i * 4 + 2] = r
    rough[i * 4 + 3] = clamp01(t.h) * 255
  }
  return { color, height, rough, size }
}

/** Ambient occlusion from the height field: a texel lower than the ground round it (mortar between bricks, a pit, a
 *  crack, the seam between boards) gets less of the light from the sky. Written into the roughness file's blue channel. */
function occlusion(p: Painted, radius: number, strength: number) {
  const { height: h, size: n } = p
  // A box blur of the height, wrapping round so it tiles, done as two passes.
  const tmp = new Float32Array(n * n), avg = new Float32Array(n * n)
  for (let y = 0; y < n; y++) {
    let sum = 0
    for (let k = -radius; k <= radius; k++) sum += h[y * n + ((k + n) % n)]
    for (let x = 0; x < n; x++) {
      tmp[y * n + x] = sum / (2 * radius + 1)
      sum += h[y * n + ((x + radius + 1) % n)] - h[y * n + ((x - radius + n) % n)]
    }
  }
  for (let x = 0; x < n; x++) {
    let sum = 0
    for (let k = -radius; k <= radius; k++) sum += tmp[((k + n) % n) * n + x]
    for (let y = 0; y < n; y++) {
      avg[y * n + x] = sum / (2 * radius + 1)
      sum += tmp[((y + radius + 1) % n) * n + x] - tmp[((y - radius + n) % n) * n + x]
    }
  }
  for (let i = 0; i < n * n; i++) {
    const ao = Math.max(0.35, clamp01(1 - Math.max(avg[i] - h[i], 0) * strength))
    p.rough[i * 4 + 2] = ao * 255
  }
}

/** A tangent-space normal map from a height field (Sobel, wrapping at the edges so it tiles). */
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

// ------------------------------------------------------------------ the materials

/** Bricks in a running bond with recessed mortar, each brick its own shade, with chipped edges, pits, soot and rain
 *  streaks. A few bricks are burnt dark and a few have a pale bloom of salt. */
interface BrickKind { palette: Rgb[]; mortar: Rgb; rough: number; chip: number; seed: number }
const RED_BRICK: BrickKind = { palette: [[0.5, 0.25, 0.17], [0.56, 0.3, 0.2], [0.45, 0.23, 0.16], [0.6, 0.36, 0.24], [0.42, 0.21, 0.15], [0.53, 0.33, 0.24], [0.38, 0.2, 0.15]], mortar: [1, 0.93, 0.82], rough: 0, chip: 1, seed: 0 }
/** Yellow stock brick: buff and sandy, softer, with dark flecks from the clinker in the clay. */
const BUFF_BRICK: BrickKind = { palette: [[0.72, 0.6, 0.4], [0.66, 0.54, 0.35], [0.76, 0.65, 0.45], [0.6, 0.5, 0.34], [0.7, 0.57, 0.36], [0.64, 0.56, 0.42]], mortar: [0.95, 0.92, 0.86], rough: 0.04, chip: 1.3, seed: 300 }
/** Engineering brick: dense blue-black, hard-fired with a faint sheen, crisp edges, thin dark mortar. */
const DARK_BRICK: BrickKind = { palette: [[0.2, 0.2, 0.23], [0.24, 0.22, 0.25], [0.17, 0.17, 0.2], [0.27, 0.24, 0.26], [0.22, 0.2, 0.21]], mortar: [0.72, 0.72, 0.72], rough: -0.3, chip: 0.4, seed: 600 }

const brick = (size: number, kind: BrickKind = RED_BRICK): Painter => {
  // A 1024 tile holds 16 courses of 4 bricks (a metre square); a larger tile holds more of them at the same size, so
  // the pattern of shades, soot and chips repeats less often across a wall.
  const k = Math.max(1, Math.round(size / 1024))
  const ROWS = 16 * k, PER = 4 * k
  const q = kind.seed
  const speck = fbm(128 * k, 5, 11 + q), blotch = fbm(8 * k, 6, 12 + q), streak = fbm2(16 * k, 3 * k, 5, 13 + q), chip = fbm(64 * k, 5, 14 + q), fine = fbm(384 * k, 3, 15 + q)
  const damp = fbm2(12 * k, 2 * k, 4, 16 + q)
  const palette = kind.palette
  const mortar = 2.4 / size * ROWS
  return (u, v) => {
    const row = Math.floor(v * ROWS), fy = v * ROWS - row
    const off = row % 2 ? 0.5 : 0
    const bx = u * PER + off, col = Math.floor(bx), fx = bx - col
    const wrapped = ((col % PER) + PER) % PER
    const s = Math.sin(row * 12.9898 + wrapped * 78.233) * 43758.5453
    const id = s - Math.floor(s)
    const edge = Math.min(fx * 4 / 16 * 4, (1 - fx) * 4 / 16 * 4, fy, 1 - fy)
    const ragged = mortar * (0.55 + chip(u, v) * 1.2 * kind.chip)
    // Soot and rain run down the wall in streaks; damp shows as darker, smoother patches. Both tile.
    const soot = smooth(0.35, 0.92, streak(u, v)) * 0.35
    const wet = smooth(0.55, 0.9, damp(u, v)) * 0.12
    if (edge < ragged) {
      const m = 0.52 + speck(u, v) * 0.22
      // A tooled joint: hollowed in the middle and rising to meet the brick at each side, set well back from the face.
      const t = edge / ragged
      return { c: scale([m * kind.mortar[0], m * kind.mortar[1], m * kind.mortar[2]], 1 - soot * 0.65 - wet), h: 0.1 + t * t * 0.2 + speck(u, v) * 0.08, r: 0.98 }
    }
    let c = palette[Math.floor(id * palette.length)]
    c = scale(c, 0.8 + speck(u * 5, v * 5) * 0.38 + (blotch(u, v) - 0.5) * 0.3 + (fine(u, v) - 0.5) * 0.1)
    if (id > 0.97) c = scale(c, 0.75)
    if (id < 0.03) c = mixRgb(c, [0.8, 0.74, 0.66], 0.45)
    c = scale(c, 1 - soot)
    const pit = fine(u * 6, v * 6) > 0.86 ? 0.18 : 0
    // Corners and edges chipped back into the brick.
    const chipAmt = smooth(ragged * 1.8, ragged * 0.4, edge) * 0.3 * kind.chip
    if (kind === BUFF_BRICK && fine(u * 3, v * 3) > 0.8) c = scale(c, 0.55)     // clinker flecks
    // The brick's arrises are rounded a little from the kiln, so its face falls away towards the joint.
    const arris = smooth(ragged * 2.6, ragged, edge) * 0.12
    return { c: scale(c, 1 - chipAmt - wet), h: 0.8 + speck(u * 3, v * 3) * 0.2 - pit - chipAmt * 0.45 - arris, r: 0.75 + kind.rough + speck(u, v) * 0.2 + chipAmt * 0.18 - wet * 0.25 }
  }
}

/** Board-formed concrete: blotches, grain at three scales, pits, tie holes, board marks, a seam where two pours met,
 *  rain streaks running down from the seam, and fine branching cracks. */
const concrete = (): Painter => {
  const grain = fbm(256, 4, 21), blotch = fbm(8, 7, 22), streak = fbm2(14, 1, 5, 23), crackN = fbm(10, 7, 24), pits = fbm(160, 4, 25), boards = fbm(2, 5, 26), fine = fbm(512, 3, 27)
  return (u, v) => {
    let k = 0.6 + (blotch(u, v) - 0.5) * 0.3 + (grain(u, v) - 0.5) * 0.16 + (fine(u, v) - 0.5) * 0.08
    // Faint marks from the formwork boards, ten to a pour.
    const plank = Math.floor(v * 10), board = boards(u, plank / 10 + 0.01)
    k += (board - 0.5) * 0.08
    const seam = Math.abs(v - 0.5) < 0.0025 ? -0.18 : 0
    // Rain: dark streaks starting under the seam and growing down the pour below it (and so on round the tile).
    const below = (v + 0.5) % 1
    const rain = smooth(0.45, 0.92, streak(u, v)) * smooth(0.0, 0.9, below) * 0.24
    const tx = (u * 6) % 1, ty = (v * 3 + 0.15) % 1
    // A tie hole is round: a cell is twice as tall as it is wide, so its height counts double (it was once the other way
    // round, which stretched every hole into a tall dark slot).
    const tieD = Math.hypot(tx - 0.5, (ty - 0.5) * 2), tie = tieD < 0.04
    const cr = Math.abs(crackN(u, v) - 0.5) < 0.004 && blotch(u * 3, v * 3) > 0.48
    const pit = pits(u, v) > 0.75 || fine(u * 4, v * 4) > 0.9
    k = k + seam - rain - (tie ? 0.32 : 0) - (cr ? 0.35 : 0) - (pit ? 0.16 : 0)
    const c: Rgb = [k * 1.03, k, k * 0.94]
    // Tie holes are cones (the plastic cone left in the wall when the form came off), pits are shallow dishes.
    const tieDepth = smooth(0.045, 0.012, tieD) * 0.55, pitDepth = Math.max(smooth(0.73, 0.82, pits(u, v)), smooth(0.89, 0.95, fine(u * 4, v * 4))) * 0.3
    return { c, h: 0.65 + (grain(u, v) - 0.5) * 0.25 + seam - tieDepth - (cr ? 0.45 : 0) - pitDepth, r: 0.84 + (grain(u * 3, v * 3) - 0.5) * 0.16 - rain * 0.5 + (pit ? 0.1 : 0) }
  }
}

/** Limestone blocks: pale and warm, each block its own shade, eroded edges, dark weathering under each joint. */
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
    if (joint) return { c: scale(c, 0.5), h: 0.08, r: 0.96 }
    // Weathering runs down the face of each block from the joint above it.
    const grime = smooth(0.25, 0, fy) * 0.3 * dirt(u, v)
    c = scale(c, 1 - grime)
    const wear = smooth(0.05, 0.0, edge) * 0.35
    return { c: scale(c, 1 - wear * 0.3), h: 0.72 + (grain(u * 2, v * 2) - 0.5) * 0.28 - wear, r: 0.82 + fine(u, v) * 0.12 }
  }
}

/** Weathered planks: grain along the board at two scales, growth rings, knots, a dark seam between boards. */
const wood = (): Painter => {
  const fine = fbm2(5, 96, 5, 41), rings = fbm2(1, 2, 4, 42), knotN = rng(43), shade = fbm(3, 4, 44), grainFine = fbm2(24, 384, 2, 45)
  const knots = Array.from({ length: 8 }, () => ({ u: knotN(), v: knotN(), r: 0.01 + knotN() * 0.025 }))
  return (u, v) => {
    const BOARDS = 6
    const b = Math.floor(v * BOARDS), fy = v * BOARDS - b
    const tone = 0.82 + ((b * 37) % 7) / 7 * 0.35
    const g = fine(u + b * 0.37, v)
    const ring = Math.sin(rings(u + b * 0.1, v) * 48 + v * Math.PI * 12) * 0.5 + 0.5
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

/** A power pole's timber: one round log, weathered grey-brown where the preservative has faded, with the grain running
 *  along u (the length of the pole; piece.gdshader turns it to run up a post), long drying checks (cracks) along the
 *  grain, and no board seams. */
const pole = (): Painter => {
  const grain = fbm2(3, 160, 4, 61), streak = fbm2(2, 24, 4, 62), blotch = fbm(5, 4, 63), check = fbm2(2, 40, 3, 64), fine = fbm(256, 2, 65), nail = rng(66)
  const nails = Array.from({ length: 5 }, () => ({ u: nail(), v: nail() }))
  return (u, v) => {
    const g = grain(u, v), st = streak(u, v), b = blotch(u, v)
    // Faded silver-grey on the weather side of the wood, darker brown where the preservative is still in it.
    let c: Rgb = mixRgb([0.3, 0.24, 0.18], [0.5, 0.46, 0.4], smooth(0.3, 0.75, b))
    c = scale(c, 0.78 + (g - 0.5) * 0.45 + (st - 0.5) * 0.3 + (fine(u, v) - 0.5) * 0.08)
    // A few long checks: thin dark cracks along the grain, opening and closing along their length.
    const ck = Math.abs(check(u, v) - 0.5)
    const crack = smooth(0.012, 0.003, ck) * smooth(0.45, 0.6, streak(u * 1.0 + 0.31, v))
    c = scale(c, 1 - crack * 0.75)
    let h = 0.55 + (g - 0.5) * 0.25 - crack * 0.4
    // Old nails and staple holes where notices were once pinned up.
    for (const n of nails) {
      const d = Math.hypot(((u - n.u + 1.5) % 1) - 0.5, (((v - n.v + 1.5) % 1) - 0.5) * 2)
      if (d < 0.006) { c = [0.2, 0.15, 0.12]; h -= 0.2 }
    }
    return { c, h, r: 0.86 + (g - 0.5) * 0.1 + crack * 0.1 }
  }
}

/** Painted steel: dark grey-blue paint, chipped where the rust shows through, rust runs, rivet lines and scratches. */
const steel = (): Painter => {
  const chip = fbm(12, 6, 51), fine = fbm(192, 3, 52), scratch = fbm2(19, 240, 3, 53), runs = fbm2(18, 2, 4, 54), micro = fbm(384, 2, 55)
  return (u, v) => {
    const rustAmt = smooth(0.62, 0.78, chip(u, v))
    const rx = (u * 8) % 1, ry = v % 0.5
    const rivet = Math.hypot(rx - 0.5, (ry - 0.06) * 8) < 0.13 || Math.hypot(rx - 0.5, (ry - 0.44) * 8) < 0.13
    let c: Rgb = scale([0.34, 0.37, 0.41], 0.88 + (fine(u, v) - 0.5) * 0.18 + (micro(u, v) - 0.5) * 0.06)
    const rust: Rgb = mixRgb([0.4, 0.18, 0.07], [0.65, 0.34, 0.13], fine(u * 2, v * 2))
    c = mixRgb(c, rust, rustAmt)
    c = mixRgb(c, [0.36, 0.2, 0.11], smooth(0.55, 0.92, runs(u, v)) * 0.35)
    const sc = Math.abs(scratch(u, v) - 0.5) < 0.0035
    if (sc) c = mixRgb(c, [0.62, 0.62, 0.64], 0.7)
    // Bare metal shows only in the scratches; paint and rust are not metallic, so the steel reads as painted steel
    // with worn edges rather than one even metal.
    const m = sc ? 0.9 : smooth(0.55, 0.62, chip(u, v)) * (1 - rustAmt) * 0.85 + 0.05
    return { c, h: 0.48 + (rivet ? 0.45 : 0) - rustAmt * 0.18 + (fine(u, v) - 0.5) * 0.05, r: mix(0.4, 0.92, rustAmt) - (sc ? 0.25 : 0) + micro(u, v) * 0.08, m }
  }
}

/** Sandstone ashlar: warm red-brown blocks laid in courses, the stone's bedding showing as fine layers across each
 *  block, soft eroded edges and arrises, and darker weathering where water sits on the joints. */
const sandstone = (): Painter => {
  const grain = fbm(128, 4, 131), blotch = fbm(6, 5, 132), erode = fbm(40, 5, 133), beds = fbm2(3, 48, 4, 134), dirt = fbm(10, 4, 135), fine = fbm(320, 2, 136)
  return (u, v) => {
    const ROWS = 5, PER = 2
    const row = Math.floor(v * ROWS), fy = v * ROWS - row
    const bx = u * PER + (row % 2 ? 0.5 : 0), col = Math.floor(bx), fx = bx - col
    const id = ((row * 29 + (((col % PER) + PER) % PER) * 13) % 11) / 11
    const edge = Math.min(fx / 2.5, (1 - fx) / 2.5, fy * 0.2, (1 - fy) * 0.2)
    const joint = edge < 0.012 + erode(u, v) * 0.016
    let c: Rgb = mixRgb([0.62, 0.38, 0.27], [0.7, 0.5, 0.36], id)
    const bed = Math.sin((v * ROWS * 14 + beds(u, v) * 6) * Math.PI) * 0.5 + 0.5
    c = scale(c, 0.86 + (grain(u, v) - 0.5) * 0.22 + (blotch(u, v) - 0.5) * 0.2 + bed * 0.08 + (fine(u, v) - 0.5) * 0.06)
    if (joint) return { c: scale(c, 0.45), h: 0.06, r: 0.97 }
    const grime = smooth(0.3, 0, fy) * 0.35 * dirt(u, v)
    // Sandstone wears soft: the arrises round off and the face pits where softer beds have weathered out.
    const wear = smooth(0.07, 0.0, edge) * 0.5
    const scoop = smooth(0.62, 0.8, erode(u * 2, v * 2)) * 0.25
    return { c: scale(c, 1 - grime - wear * 0.25 - scoop * 0.3), h: 0.7 + (bed - 0.5) * 0.08 + (grain(u, v) - 0.5) * 0.2 - wear - scoop, r: 0.9 + fine(u, v) * 0.08 }
  }
}

/** Granite: polished grey blocks flecked with black mica, pale quartz and pink feldspar, with fine tight joints. Hard
 *  and smooth: the light catches it. */
const granite = (): Painter => {
  const crystal = fbm(220, 2, 141), grain = fbm(90, 3, 142), cloud = fbm(5, 5, 143), mica = fbm(300, 1, 144), dirt = fbm(12, 4, 145)
  return (u, v) => {
    const ROWS = 3, PER = 2
    const row = Math.floor(v * ROWS), fy = v * ROWS - row
    const bx = u * PER + (row % 2 ? 0.5 : 0), col = Math.floor(bx), fx = bx - col
    const id = ((row * 17 + (((col % PER) + PER) % PER) * 23) % 7) / 7
    const edge = Math.min(fx / 2, (1 - fx) / 2, fy / 3, (1 - fy) / 3)
    if (edge < 0.005) return { c: [0.3, 0.3, 0.3], h: 0.1, r: 0.9 }
    const x = crystal(u, v)
    let c: Rgb = scale([0.55, 0.54, 0.55], 0.85 + (cloud(u, v) - 0.5) * 0.15 + id * 0.08)
    if (x > 0.66) c = mixRgb(c, [0.7, 0.55, 0.52], smooth(0.66, 0.76, x))          // feldspar
    if (x < 0.34) c = mixRgb(c, [0.84, 0.83, 0.8], smooth(0.34, 0.26, x))          // quartz
    const m = mica(u, v)
    if (m > 0.78) c = scale(c, 0.25)                                               // mica
    c = scale(c, 1 - smooth(0.25, 0, fy) * 0.15 * dirt(u, v))
    return { c, h: 0.75 + (grain(u, v) - 0.5) * 0.06, r: 0.32 + (grain(u, v) - 0.5) * 0.12 + smooth(0.6, 0.9, dirt(u, v)) * 0.25, m: m > 0.78 ? 0.25 : 0 }
  }
}

/** Precast concrete panels: smooth and pale, cast in a factory mould, with chamfered joints between panels, fine
 *  pinholes, lifting-anchor plugs and faint rust stains running down from the fixings. */
const precast = (): Painter => {
  const grain = fbm(256, 3, 151), blotch = fbm(5, 6, 152), pins = fbm(200, 2, 153), stain = fbm2(20, 2, 4, 154), fine = fbm(512, 2, 155)
  return (u, v) => {
    const PU = 2, PV = 2
    const fx = (u * PU) % 1, fy = (v * PV) % 1
    const id = ((Math.floor(u * PU) * 7 + Math.floor(v * PV) * 3) % 5) / 5
    const edge = Math.min(fx, 1 - fx, fy, 1 - fy)
    let k = 0.7 + (id - 0.5) * 0.04 + (blotch(u, v) - 0.5) * 0.1 + (grain(u, v) - 0.5) * 0.06 + (fine(u, v) - 0.5) * 0.03
    if (edge < 0.012) return { c: [0.28, 0.27, 0.26], h: 0.05, r: 1 }
    const chamfer = smooth(0.03, 0.012, edge)
    const plug = Math.hypot(fx - 0.5, fy - 0.12) < 0.018
    const rust = smooth(0.6, 0.95, stain(u, v)) * smooth(0.1, 0.5, fy) * 0.18
    const pin = pins(u, v) > 0.85
    k = k - chamfer * 0.12 - (plug ? 0.1 : 0) - (pin ? 0.12 : 0)
    const c: Rgb = mixRgb([k * 1.01, k, k * 0.96], [0.55, 0.36, 0.22], rust)
    return { c, h: 0.7 - chamfer * 0.5 - (plug ? 0.15 : 0) - (pin ? 0.2 : 0), r: 0.62 + (grain(u, v) - 0.5) * 0.1 + (pin ? 0.2 : 0) + rust * 0.3 }
  }
}

/** Aluminium cladding: brushed panels with a fine grain running along them, recessed joints, a row of rivets along
 *  each joint and a dull film of grime where rain runs off. Bare metal throughout. */
const aluminium = (): Painter => {
  const brush = fbm2(4, 320, 2, 161), patch = fbm(6, 4, 162), rain = fbm2(24, 2, 4, 163), fine = fbm(256, 2, 164)
  return (u, v) => {
    const PU = 2, PV = 1
    const fx = (u * PU) % 1, fy = (v * PV) % 1
    const edge = Math.min(fx, 1 - fx, fy, 1 - fy)
    if (edge < 0.01) return { c: [0.16, 0.16, 0.17], h: 0.02, r: 0.8, m: 0.3 }
    const rivet = (Math.abs(fx - 0.03) < 0.012 || Math.abs(fx - 0.97) < 0.012) && Math.abs(((fy * 12) % 1) - 0.5) < 0.12
    const grime = smooth(0.55, 0.9, rain(u, v)) * 0.25
    const k = 0.66 + (brush(u, v) - 0.5) * 0.08 + (patch(u, v) - 0.5) * 0.08 + (fine(u, v) - 0.5) * 0.03
    const c: Rgb = scale([k * 0.98, k, k * 1.02], 1 - grime)
    return { c, h: 0.6 + (rivet ? 0.3 : 0) + (brush(u, v) - 0.5) * 0.04, r: 0.32 + (brush(u, v) - 0.5) * 0.12 + grime * 0.5, m: 1 - grime * 0.5 }
  }
}

/** Plaster on studs: painted gypsum board, pale and matte. Boards 1.2 m wide meet in taped and filled seams that show
 *  only as a faint change of sheen and a slight hollow; the screw heads along every stud (0.6 m apart, a screw every
 *  0.3 m) are filled and painted over as small dimples; the paint carries a fine roller stipple, soft clouding where
 *  the coats went on unevenly, and a few faint scuffs. */
const plaster = (): Painter => {
  const stipple = fbm(384, 2, 181), cloud = fbm(6, 5, 182), scuff = fbm2(24, 6, 4, 183), fine = fbm(768, 1, 184), filler = fbm(4, 3, 185)
  return (u, v) => {
    // A tile is 2.4 m: board seams at u = 0 and 0.5, studs every quarter, a screw every eighth of the height.
    const su = (u * 4) % 1, sv = (v * 8) % 1
    const seam = Math.min(u % 0.5, 0.5 - (u % 0.5)) * 2.4    // metres to the nearest seam
    const tape = smooth(0.06, 0.0, seam) * (0.6 + filler(u, v) * 0.4)
    const screw = Math.hypot(Math.min(su, 1 - su) * 0.6, Math.min(sv, 1 - sv) * 0.3) < 0.006
    const sc = smooth(0.7, 0.95, scuff(u, v)) * 0.08
    let k = 0.8 + (cloud(u, v) - 0.5) * 0.05 + (stipple(u, v) - 0.5) * 0.035 + (fine(u, v) - 0.5) * 0.02 - sc
    k += tape * 0.012 + (screw ? 0.015 : 0)
    const c: Rgb = [k * 1.01, k * 0.995, k * 0.96]
    const h = 0.6 + (stipple(u, v) - 0.5) * 0.05 + (fine(u, v) - 0.5) * 0.02 - tape * 0.025 - (screw ? 0.06 : 0)
    return { c, h, r: 0.86 + (stipple(u, v) - 0.5) * 0.08 - tape * 0.12 - (screw ? 0.1 : 0) + sc * 0.5 }
  }
}

/** Upholstery fabric: a fine plain weave, warp and weft passing over and under each other at every crossing, with
 *  slubs where the yarn runs thick, a soft nap that catches the light in broad patches, and pilling where it is worn.
 *  Pale and neutral, so a piece's paint gives it its colour. Never metal, and rough all over. */
const fabric = (): Painter => {
  const slubU = fbm2(6, 192, 2, 181), slubV = fbm2(192, 6, 2, 182), nap = fbm(5, 4, 183), fine = fbm(256, 2, 184), pill = fbm(96, 2, 185)
  return (u, v) => {
    // 192 threads across the tile each way, offset by half a thread so the tile's edge runs down the middle of one
    // (along a thread the colour changes smoothly; between threads it jumps, which would show as a line at the edge).
    const N = 192
    const tu = u * N + 0.5, tv = v * N + 0.5
    const fu = tu - Math.floor(tu), fv = tv - Math.floor(tv)
    // At each crossing one thread lies on top: the warp (running down) on even crossings, the weft on odd ones.
    const warpOver = ((Math.floor(tu) + Math.floor(tv)) & 1) === 0
    const across = warpOver ? Math.sin(fu * Math.PI) : Math.sin(fv * Math.PI)
    const along = warpOver ? Math.sin(fv * Math.PI) : Math.sin(fu * Math.PI)
    const slub = warpOver ? slubU(u, v) : slubV(u, v)
    const gap = smooth(0.25, 0.0, across)
    const worn = smooth(0.8, 0.92, pill(u, v))
    let k = 0.66 + (slub - 0.5) * 0.14 + (nap(u, v) - 0.5) * 0.1 + (fine(u, v) - 0.5) * 0.04 + along * 0.04 - gap * 0.2 + worn * 0.05
    const c: Rgb = [k * 1.0, k * 0.98, k * 0.95]
    return { c, h: 0.35 + across * 0.4 + along * 0.1 + (slub - 0.5) * 0.15 + worn * 0.1, r: 0.88 + gap * 0.08 - (nap(u, v) - 0.5) * 0.06 }
  }
}

/** Grit: the fine pits, grains and scratches of a weathered surface, seen from a metre away. Only its normal map is
 *  used, as the close-up detail layer laid over brick, stone and concrete (piece.gdshader). */
const grit = (): Painter => {
  const a = fbm(256, 3, 171), b = fbm(64, 4, 172), c = fbm2(40, 400, 2, 173)
  return (u, v) => {
    const pit = a(u, v) > 0.78 ? 0.25 : 0
    return { c: [0.5, 0.5, 0.5], h: 0.5 + (b(u, v) - 0.5) * 0.5 + (a(u, v) - 0.5) * 0.4 - pit - (Math.abs(c(u, v) - 0.5) < 0.004 ? 0.15 : 0), r: 0.8 }
  }
}

/** Window glass: nearly clear, with dust in patches, a few spots and streaks where rain ran down. */
const glass = (): Painter => {
  const dust = fbm(12, 5, 61), streak = fbm2(60, 2, 3, 62), spots = fbm(64, 2, 63)
  return (u, v) => {
    const d = smooth(0.4, 0.85, dust(u, v)) * 0.3 + smooth(0.55, 0.92, streak(u, v)) * 0.18
    const spot = spots(u, v) > 0.82 ? 0.12 : 0
    const k = 1 - d * 0.65 - spot
    return { c: [k * 0.9, k * 0.96, k], h: 0.5 - spot * 0.1, r: 0.04 + d * 0.65 + spot * 0.3 }
  }
}

/** A tiling scatter of stones, one to each of cells by cells cells, each its own size (minR to maxR of a cell), shape
 *  (a little long, turned any way) and place. At (u, v): how far into the nearest stone (1 at its middle, 0 on its rim,
 *  below 0 outside) and a number for that stone. */
function stones(cells: number, seed: number, minR: number, maxR: number) {
  const r = rng(seed), n = cells * cells
  const px = new Float32Array(n), py = new Float32Array(n), rad = new Float32Array(n), id = new Float32Array(n)
  const ca = new Float32Array(n), sa = new Float32Array(n), el = new Float32Array(n)
  for (let i = 0; i < n; i++) {
    px[i] = 0.05 + 0.9 * r(); py[i] = 0.05 + 0.9 * r(); rad[i] = minR + (maxR - minR) * r(); id[i] = r()
    const a = r() * Math.PI; ca[i] = Math.cos(a); sa[i] = Math.sin(a); el[i] = 0.65 + 0.35 * r()
  }
  const wrap = (k: number) => ((k % cells) + cells) % cells
  return (u: number, v: number) => {
    const x = u * cells, y = v * cells, x0 = Math.floor(x), y0 = Math.floor(y)
    let best = -9, bid = 0
    for (let dy = -1; dy <= 1; dy++) for (let dx = -1; dx <= 1; dx++) {
      const cx = x0 + dx, cy = y0 + dy, k = wrap(cy) * cells + wrap(cx)
      const ox = x - (cx + px[k]), oy = y - (cy + py[k])
      const a = ox * ca[k] + oy * sa[k], b = (-ox * sa[k] + oy * ca[k]) / el[k]
      // A flat-sided, angular outline rather than a disc: the larger of a round and a squarer measure.
      const d = Math.max(Math.hypot(a, b), (Math.abs(a) + Math.abs(b)) * 0.78) / rad[k]
      const t = 1 - d
      if (t > best) { best = t; bid = id[k] }
    }
    return { t: best, id: bid }
  }
}

/** Old asphalt: discrete stones of crushed aggregate, 1 to 2 cm and 3 to 6 mm, set in a dark binder that traffic has
 *  worn off their tops in patches (pale grey where worn, near black where fresh). The surface is near flat: the stones
 *  stand a millimetre or two proud, their tops worn flat. Black tar seams, oil stains and the odd crack. */
const asphalt = (): Painter => {
  const big = stones(256, 76, 0.26, 0.56), small = stones(640, 77, 0.24, 0.5)
  const wear = fbm(4, 4, 72), crack = fbm(5, 5, 73), oil = fbm(3, 3, 74), binder = fbm(512, 2, 78), rag = fbm(1024, 1, 79), patch = fbm(24, 3, 80)
  return (u, v) => {
    const w = wear(u, v), bn = binder(u, v), rg = (rag(u, v) - 0.5) * 0.3
    // How much binder has worn off the stones: in broad patches, and a little everywhere.
    const worn = smooth(0.3, 0.75, w * 0.7 + patch(u, v) * 0.3)
    let k = 0.125 + (bn - 0.5) * 0.035 + worn * 0.04
    let h = 0.42 + (bn - 0.5) * 0.03
    let r = 0.92
    const b = big(u, v), s = small(u, v)
    const tb = b.t + rg * 0.6, ts = s.t + rg
    if (tb > 0) {
      const top = smooth(0, 0.3, tb)
      // Grey to blue-grey to buff crushed stone, each stone its own shade, under a film of binder where not worn.
      const tone = 0.21 + 0.24 * b.id + (b.id > 0.85 ? 0.08 : 0)
      const film = mix(0.75, 0.15, worn)
      k = mix(k, mix(tone, k * 1.15, film), top)
      h = mix(h, 0.46 + 0.06 * Math.min(1, tb * 2.2), top)
      r = mix(r, mix(0.62, 0.85, film), top)
    } else if (ts > 0) {
      const top = smooth(0, 0.3, ts)
      const tone = 0.19 + 0.2 * s.id
      const film = mix(0.6, 0.2, worn)
      k = mix(k, mix(tone, k * 1.1, film), top)
      h = mix(h, 0.44 + 0.03 * Math.min(1, ts * 2), top)
      r = mix(r, 0.75, top)
    }
    const o = smooth(0.6, 0.85, oil(u, v))
    k *= 1 - o * 0.35
    r -= o * 0.25
    // Cracks only in the older, more worn patches, sealed with tar: near black but not drawn on, and narrow.
    const cr = Math.abs(crack(u, v) - 0.5) < 0.003 && worn > 0.45
    if (cr) { k = Math.min(k, 0.065); h -= 0.15 }
    return { c: [k * 1.02, k, k * 0.97], h, r }
  }
}

/** Concrete paving slabs, 60 cm square: each slab its own shade, worn edges, dark joints with grit in them. */
const pavers = (): Painter => {
  const grain = fbm(128, 3, 81), blotch = fbm(6, 5, 82), stain = fbm(8, 4, 83), fine = fbm(256, 2, 84)
  return (u, v) => {
    const N = 4, fx = (u * N) % 1, fy = (v * N) % 1
    const id = ((Math.floor(u * N) * 13 + Math.floor(v * N) * 7) % 11) / 11
    const edge = Math.min(fx, 1 - fx, fy, 1 - fy)
    const k = 0.56 + (id - 0.5) * 0.12 + (grain(u, v) - 0.5) * 0.12 + (blotch(u, v) - 0.5) * 0.12 - smooth(0.55, 0.92, stain(u, v)) * 0.15 + (fine(u, v) - 0.5) * 0.05
    if (edge < 0.018) return { c: [0.2, 0.19, 0.18], h: 0.08 + (edge / 0.018) * 0.12, r: 1 }
    const wear = smooth(0.06, 0.012, edge) * 0.25
    return { c: [k * 1.04, k, k * 0.93], h: 0.72 + (grain(u, v) - 0.5) * 0.18 - wear, r: 0.82 + fine(u, v) * 0.1 }
  }
}

/** Dry grass with bare patches. */
const grass = (): Painter => {
  const blade = fbm(160, 3, 91), patch = fbm(6, 5, 92), tone = fbm(12, 4, 93), fine = fbm(320, 2, 94)
  return (u, v) => {
    const bare = smooth(0.55, 0.78, patch(u, v))
    const g: Rgb = mixRgb([0.28, 0.36, 0.14], [0.5, 0.48, 0.24], tone(u, v))
    const c = mixRgb(scale(g, 0.68 + blade(u, v) * 0.65 + (fine(u, v) - 0.5) * 0.1), [0.4, 0.32, 0.22], bare)
    return { c, h: 0.38 + blade(u, v) * 0.45 * (1 - bare), r: 0.94 }
  }
}

/** Clusters of leaves, light on top of each cluster and dark in the gaps. */
const leaves = (): Painter => {
  const cell = fbm(32, 4, 101), fine = fbm(128, 3, 102)
  return (u, v) => {
    const t = cell(u, v), f = fine(u, v)
    const lit = smooth(0.3, 0.8, t)
    const c: Rgb = scale(mixRgb([0.14, 0.23, 0.08], [0.48, 0.56, 0.2], lit), 0.82 + f * 0.45)
    return { c, h: t * 0.85 + f * 0.25, r: 0.78 }
  }
}

/** Bark: deep fissures running up the trunk. */
const bark = (): Painter => {
  const fiss = fbm2(35, 4, 5, 111), fine = fbm(96, 3, 112)
  return (u, v) => {
    const f = fiss(u, v)
    const k = 0.2 + f * 0.28 + (fine(u, v) - 0.5) * 0.1
    return { c: [k * 1.18, k * 0.92, k * 0.72], h: f, r: 0.94 }
  }
}

/** Far-off buildings: a grid of windows, some lit by the low sun, some dark, on concrete. */
const facade = (): Painter => {
  const base = concrete(), win = rng(121)
  const lit = Array.from({ length: 64 }, () => win())
  return (u, v, x, y) => {
    const fx = (u * 8) % 1, fy = (v * 8) % 1
    const t = base(u, v, x, y)
    if (fx > 0.18 && fx < 0.82 && fy > 0.25 && fy < 0.8) {
      const l = lit[Math.floor(u * 8) + Math.floor(v * 8) * 8]
      const c: Rgb = l > 0.85 ? [0.85, 0.66, 0.42] : [0.12 + l * 0.08, 0.14 + l * 0.08, 0.17 + l * 0.08]
      return { c, h: 0.2, r: 0.1 }
    }
    return t
  }
}

/** Suspended ceiling tiles: 600 mm squares of mineral fibre laid in a white painted steel grid. The tiles sit a little
 *  above the grid's flanges with a bevelled edge, and their faces carry the fine fissures and pinholes of pressed
 *  mineral fibre. The grid is painted steel, slightly glossy, and catches a little grime along its joints; each tile
 *  is its own shade, and here and there one is yellowed or has a faint brown ring where water once came through. */
const ceilingTile = (): Painter => {
  const fiss = fbm2(90, 30, 3, 181), pins = fbm(320, 1, 182), fine = fbm(256, 2, 183), blotch = fbm(4, 4, 184), ring = fbm(24, 3, 185)
  return (u, v) => {
    const T = 4
    const fx = (u * T) % 1, fy = (v * T) % 1
    const tx = Math.floor(u * T), ty = Math.floor(v * T)
    const id = ((tx * 7 + ty * 13 + tx * ty * 3) % 11) / 11
    const edge = Math.min(fx, 1 - fx, fy, 1 - fy)
    // The grid: a flat painted flange 24 mm wide (0.02 of a tile on each side) standing proud of the tiles.
    if (edge < 0.02) {
      const k = 0.8 + (fine(u, v) - 0.5) * 0.04 - smooth(0.55, 0.9, blotch(u, v)) * 0.05
      return { c: [k, k, k * 0.98], h: 0.85, r: 0.38 + (fine(u, v) - 0.5) * 0.06, m: 0.08 }
    }
    // The tile's bevelled edge drops into the grid, the face itself is flat with fissures and pinholes in it.
    const bevel = smooth(0.06, 0.02, edge)
    const f = fiss(u, v)
    const crack = Math.abs(f - 0.5) < 0.012 ? 1 : 0
    const pin = pins(u, v) > 0.86 ? 1 : 0
    const k = 0.8 + (id - 0.5) * 0.03 + (fine(u, v) - 0.5) * 0.05 - crack * 0.05 - pin * 0.06 - bevel * 0.08
    let c: Rgb = [k, k * 0.995, k * 0.97]
    // One tile in eleven yellowed with age, one in nineteen with a faint water ring.
    if (id > 0.9) c = mixRgb(c, [0.78, 0.72, 0.58], 0.35)
    if ((tx * 5 + ty * 3) % 19 === 4) {
      const d = Math.hypot(fx - 0.5, fy - 0.45) + (ring(u, v) - 0.5) * 0.12
      c = mixRgb(c, [0.6, 0.48, 0.32], smooth(0.22, 0.27, d) * smooth(0.33, 0.27, d) * 0.6 + smooth(0.3, 0, d) * 0.12)
    }
    return { c, h: 0.6 - bevel * 0.35 - crack * 0.12 - pin * 0.18 + (fine(u, v) - 0.5) * 0.04, r: 0.92 - bevel * 0.05 }
  }
}

/** Clay roof tiles: rows of interlocking pantiles, each course lapping the one below so its lower edge throws a dark
 *  line of shadow, every tile a slightly different fired orange-red (a few darker, overburnt), the S-curve of each
 *  pantile as a rolling ridge across the row, lichen and moss in pale green-grey patches gathered along the laps, and
 *  soot and rain darkening it in streaks running down the slope. Tiles are 0.25 m wide, courses 0.2 m: a 2 m tile
 *  holds 10 courses of 8. */
const roofTile = (size: number): Painter => {
  const k = Math.max(1, Math.round(size / 1024))
  const ROWS = 5 * k, PER = 4 * k
  const speck = fbm(96 * k, 5, 171), blotch = fbm(6 * k, 5, 172), streak = fbm2(12 * k, 2 * k, 4, 173), moss = fbm(24 * k, 5, 174), fine = fbm(320 * k, 3, 175)
  const palette: Rgb[] = [[0.62, 0.3, 0.17], [0.68, 0.36, 0.2], [0.56, 0.27, 0.16], [0.72, 0.4, 0.24], [0.6, 0.33, 0.2], [0.5, 0.25, 0.16]]
  return (u, v) => {
    const row = Math.floor(v * ROWS), fy = v * ROWS - row
    const off = row % 2 ? 0.5 : 0
    const bx = u * PER + off, col = Math.floor(bx), fx = bx - col
    const wrapped = ((col % PER) + PER) % PER
    const s = Math.sin(row * 17.13 + wrapped * 61.7) * 43758.5453
    const id = s - Math.floor(s)
    // The pantile's roll: high along most of the tile, dipping into the channel near one edge.
    const roll = Math.sin(fx * Math.PI * 2 - 0.6) * 0.5 + 0.5
    // The lap: the bottom tenth of each course is the shadowed lower edge of the course above.
    const lap = smooth(0.12, 0.0, fy)
    const side = Math.min(fx, 1 - fx)
    let c = palette[Math.floor(id * palette.length)]
    c = scale(c, 0.82 + speck(u * 4, v * 4) * 0.3 + (blotch(u, v) - 0.5) * 0.28 + (fine(u, v) - 0.5) * 0.08 + roll * 0.12)
    if (id > 0.95) c = scale(c, 0.68)
    const lichen = smooth(0.62, 0.8, moss(u, v)) * (0.4 + lap * 0.6)
    c = mixRgb(c, mixRgb([0.5, 0.52, 0.38], [0.72, 0.72, 0.62], fine(u * 2, v * 2)), lichen * 0.75)
    const soot = smooth(0.4, 0.92, streak(u, v)) * 0.3
    c = scale(c, (1 - soot) * (1 - lap * 0.62) * (side < 0.03 ? 0.7 : 1))
    const h = 0.45 + roll * 0.35 + fy * 0.15 - lap * 0.4 + lichen * 0.06 + (fine(u, v) - 0.5) * 0.04
    return { c, h, r: 0.72 + speck(u, v) * 0.14 + lichen * 0.16 - soot * 0.1 }
  }
}

/** Asphalt shingles: three-tab strips laid in courses, each tab 0.33 m wide and 0.14 m showing, the slots between tabs
 *  and the lower edge of each course in shadow, the mineral granules on top as a fine salt-and-pepper grain in two or
 *  three greys, a few tabs a shade darker or bleached, granules worn off in places to the black asphalt, and algae
 *  streaks running down the slope. */
const shingle = (size: number): Painter => {
  const k = Math.max(1, Math.round(size / 1024))
  const ROWS = 7 * k, PER = 3 * k
  const grain = fbm(512 * k, 2, 181), mid = fbm(64 * k, 4, 182), blotch = fbm(5 * k, 5, 183), streak = fbm2(10 * k, 2 * k, 4, 184), wear = fbm(32 * k, 5, 185)
  return (u, v) => {
    const row = Math.floor(v * ROWS), fy = v * ROWS - row
    const off = (row % 3) / 3
    const bx = u * PER + off, col = Math.floor(bx), fx = bx - col
    const wrapped = ((col % PER) + PER) % PER
    const s = Math.sin(row * 23.7 + wrapped * 41.3) * 43758.5453
    const id = s - Math.floor(s)
    const slot = Math.min(fx, 1 - fx) < 0.012 && fy > 0.25
    const lap = smooth(0.1, 0.0, fy)
    const g = grain(u, v)
    let base = 0.2 + (g > 0.62 ? 0.16 : g < 0.38 ? -0.06 : 0) + (mid(u, v) - 0.5) * 0.08
    base *= 0.9 + id * 0.2 + (blotch(u, v) - 0.5) * 0.25
    let c: Rgb = [base * 1.02, base, base * 0.97]
    const bare = smooth(0.74, 0.82, wear(u, v))
    c = mixRgb(c, [0.07, 0.07, 0.075], bare * 0.8)
    const algae = smooth(0.5, 0.95, streak(u, v)) * 0.35
    c = mixRgb(c, [0.1, 0.11, 0.1], algae)
    if (slot) return { c: scale(c, 0.25), h: 0.05, r: 0.95 }
    c = scale(c, 1 - lap * 0.6)
    return { c, h: 0.5 + fy * 0.25 - lap * 0.4 + (g - 0.5) * 0.12 - bare * 0.05, r: 0.88 - bare * 0.12 + (g - 0.5) * 0.08 }
  }
}

/** Corrugated galvanised steel sheet: a sine-wave profile, ribs 76 mm apart running down the sheet, as raised and
 *  shaded ridges in the height map; the zinc's crystalline spangle as faint patches of brighter and duller metal;
 *  rows of fixings along the purlin lines; sheets 0.9 m wide meeting at a lap; white rust bloom and brown rust
 *  streaking down from the fixings and laps where the coating has worn through. */
const corrugated = (size: number): Painter => {
  const k = Math.max(1, Math.round(size / 1024))
  const RIBS = 12 * k, SHEETS = k
  const spangle = fbm(40 * k, 3, 191), fine = fbm(256 * k, 2, 192), streak = fbm2(20 * k, 2 * k, 4, 193), patch = fbm(6 * k, 5, 194), bloom = fbm(18 * k, 4, 195)
  return (u, v) => {
    const wave = Math.sin(u * RIBS * Math.PI * 2) * 0.5 + 0.5
    const fx = (u * SHEETS) % 1
    const lapLine = Math.min(fx, 1 - fx) < 0.008
    const fy = (v * 2) % 1
    const screwRow = Math.abs(fy - 0.08) < 0.012 && wave > 0.9
    const sp = spangle(u, v)
    let k2 = 0.6 + (sp > 0.6 ? 0.06 : sp < 0.4 ? -0.05 : 0) + (fine(u, v) - 0.5) * 0.04 + (patch(u, v) - 0.5) * 0.1
    let c: Rgb = [k2 * 0.97, k2, k2 * 1.02]
    // Rust runs from each fixing row and lap downwards; white zinc bloom in broad soft patches.
    const rustRun = smooth(0.6, 0.92, streak(u, v)) * smooth(0.6, 0.1, fy) * 0.7
    const white = smooth(0.66, 0.85, bloom(u, v)) * 0.35
    c = mixRgb(c, [0.82, 0.82, 0.8], white)
    c = mixRgb(c, mixRgb([0.42, 0.2, 0.09], [0.62, 0.35, 0.15], fine(u * 3, v * 3)), rustRun)
    // The ribs' sides face away from the sky: a touch darker in the valleys.
    c = scale(c, 0.82 + wave * 0.22)
    if (lapLine) c = scale(c, 0.45)
    if (screwRow) return { c: [0.3, 0.3, 0.32], h: 0.98, r: 0.5, m: 0.6 }
    const m = (1 - rustRun) * (1 - white * 0.6) * 0.85
    return { c, h: 0.15 + wave * 0.75 + (fine(u, v) - 0.5) * 0.02, r: 0.35 + (1 - sp) * 0.12 + rustRun * 0.5 + white * 0.35, m }
  }
}

const RECIPES: Record<SurfaceName, { size: number; metres: number; bump: number; make: (size: number) => Painter }> = {
  brick: { size: 2048, metres: 2, bump: 3.5, make: brick },
  brick_buff: { size: 2048, metres: 2, bump: 3.5, make: (n) => brick(n, BUFF_BRICK) },
  brick_dark: { size: 2048, metres: 2, bump: 3, make: (n) => brick(n, DARK_BRICK) },
  sandstone: { size: 2048, metres: 2.0, bump: 3, make: sandstone },
  granite: { size: 2048, metres: 2.4, bump: 1.5, make: granite },
  precast: { size: 2048, metres: 3.0, bump: 2, make: precast },
  aluminium: { size: 2048, metres: 2.4, bump: 1.5, make: aluminium },
  concrete: { size: 2048, metres: 2.4, bump: 2.6, make: concrete },
  stone: { size: 2048, metres: 1.6, bump: 3, make: stone },
  wood: { size: 1024, metres: 1.2, bump: 3, make: wood },
  pole: { size: 1024, metres: 2.0, bump: 3, make: pole },
  steel: { size: 1024, metres: 1.5, bump: 2.4, make: steel },
  glass: { size: 256, metres: 2, bump: 0, make: glass },
  asphalt: { size: 2048, metres: 4, bump: 2, make: asphalt },
  pavers: { size: 1024, metres: 2.4, bump: 2, make: pavers },
  grass: { size: 512, metres: 3, bump: 2, make: grass },
  leaves: { size: 512, metres: 1.5, bump: 3, make: leaves },
  bark: { size: 512, metres: 1, bump: 3, make: bark },
  facade: { size: 512, metres: 24, bump: 1, make: facade },
  grit: { size: 1024, metres: 0.25, bump: 2.5, make: grit },
  plaster: { size: 1024, metres: 2.4, bump: 1.2, make: plaster },
  ceiling_tile: { size: 1024, metres: 2.4, bump: 1.5, make: ceilingTile },
  fabric: { size: 1024, metres: 0.6, bump: 1.2, make: fabric },
  roof_tile: { size: 2048, metres: 2, bump: 3, make: roofTile },
  shingle: { size: 2048, metres: 2.33, bump: 2.2, make: shingle },
  corrugated: { size: 2048, metres: 1.82, bump: 4, make: corrugated },
  // The materials added to the registry on Dec 29 (tools/paint_added.ts).
  ...added({ fbm, fbm2, rng, smooth, mix, mixRgb, scale }),
}


// ------------------------------------------------------------------ PNG writing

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
/** An 8-bit PNG from RGBA bytes: RGB (alpha dropped), or RGBA when alpha is set. */
function png(rgba: Uint8ClampedArray, size: number, alpha = false): Buffer {
  const ch = alpha ? 4 : 3
  const raw = new Uint8Array(size * (size * ch + 1))
  for (let y = 0; y < size; y++) {
    raw[y * (size * ch + 1)] = 0
    for (let x = 0; x < size; x++) for (let k = 0; k < ch; k++) raw[y * (size * ch + 1) + 1 + x * ch + k] = rgba[(y * size + x) * 4 + k]
  }
  const ihdr = new Uint8Array(13), dv = new DataView(ihdr.buffer)
  dv.setUint32(0, size); dv.setUint32(4, size); ihdr[8] = 8; ihdr[9] = alpha ? 6 : 2
  return Buffer.concat([Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]), chunk("IHDR", ihdr), chunk("IDAT", deflateSync(raw, { level: 9 })), chunk("IEND", new Uint8Array())])
}

/** The surfaces whose relief is deep enough for the shaders' parallax: mortar joints, block joints, tie holes and pits,
 *  stones in the asphalt, joints between slabs, the laps of tiles and shingles, the corrugations. */
const HEIGHT = new Set(["brick", "brick_buff", "brick_dark", "sandstone", "stone", "concrete", "precast", "asphalt", "pavers", "roof_tile", "shingle", "corrugated", ...ADDED_HEIGHT])

/** The height field alone, in the red channel of an RGB file (green and blue left black). */
function heights(p: Painted): Uint8ClampedArray {
  const n = p.size, out = new Uint8ClampedArray(n * n * 4)
  for (let i = 0; i < n * n; i++) { out[i * 4] = clamp01(p.height[i]) * 255; out[i * 4 + 3] = 255 }
  return out
}

const out = join(dirname(fileURLToPath(import.meta.url)), "..", "textures")
mkdirSync(out, { recursive: true })
const metres: Record<string, number> = {}
const only = process.env.ONLY ? new Set(process.env.ONLY.split(",")) : null
for (const [name, r] of Object.entries(RECIPES)) {
  if (only && !only.has(name)) continue
  albedoRange = name === "glass" ? [0, 1] : [0.04, 0.85]
  const p = paint(r.size, r.make(r.size))
  writeFileSync(join(out, `${name}_albedo.png`), png(p.color, r.size))
  writeFileSync(join(out, `${name}_normal.png`), png(normals(p, r.bump), r.size))
  occlusion(p, Math.max(2, Math.round(r.size / 160)), 2.2)
  writeFileSync(join(out, `${name}_rough.png`), png(p.rough, r.size, true))
  if (HEIGHT.has(name)) writeFileSync(join(out, `${name}_h.png`), png(heights(p), r.size))
  metres[name] = r.metres
  console.log("painted", name, r.size)
}
if (!only) writeFileSync(join(out, "surfaces.json"), JSON.stringify(metres, null, 2) + "\n")
