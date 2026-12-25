// Surface textures for the demolition block, painted by code when the window opens: colour, bumps (as a normal map)
// and shine (as a roughness map) for every material, with the wear a real city has: soot and rain streaks on brick,
// formwork marks and cracks in concrete, chipped paint and rust on steel, grain and knots in wood, oil stains on the road.
// Nothing is loaded or copied from anywhere; each is built from noise and simple shapes, and every texture tiles.
//
// Textures are laid on the pieces by their size in metres (box mapping, see boxMapped), so a brick is the same size on
// a short wall and a long one, and a wall made of many pieces reads as one wall until it breaks.
import { CanvasTexture, RepeatWrapping, SRGBColorSpace, type Material, type MeshStandardMaterial, type WebGLRenderer } from "three"

export type SurfaceName = "brick" | "concrete" | "stone" | "wood" | "steel" | "glass" | "asphalt" | "pavers" | "grass" | "leaves" | "bark" | "facade"

export interface Surface {
  map: CanvasTexture
  normalMap: CanvasTexture
  roughnessMap: CanvasTexture
  /** How many metres one copy of the texture covers. */
  metres: number
}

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

const clamp01 = (v: number) => (v < 0 ? 0 : v > 1 ? 1 : v)
const smooth = (a: number, b: number, v: number) => { const t = clamp01((v - a) / (b - a)); return t * t * (3 - 2 * t) }
const mix = (a: number, b: number, t: number) => a + (b - a) * t
type Rgb = [number, number, number]
const mixRgb = (a: Rgb, b: Rgb, t: number): Rgb => [mix(a[0], b[0], t), mix(a[1], b[1], t), mix(a[2], b[2], t)]
const scale = (a: Rgb, k: number): Rgb => [a[0] * k, a[1] * k, a[2] * k]

// ------------------------------------------------------------------ painting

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
    // Roughness is read from the green channel.
    rough[i * 4] = r; rough[i * 4 + 1] = r; rough[i * 4 + 2] = r; rough[i * 4 + 3] = 255
  }
  return { color, height, rough, size }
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

function canvasTexture(data: Uint8ClampedArray, size: number, srgb: boolean): CanvasTexture {
  const canvas = document.createElement("canvas")
  canvas.width = canvas.height = size
  const ctx = canvas.getContext("2d")!
  ctx.putImageData(new ImageData(data as unknown as Uint8ClampedArray<ArrayBuffer>, size, size), 0, 0)
  const t = new CanvasTexture(canvas)
  t.wrapS = t.wrapT = RepeatWrapping
  if (srgb) t.colorSpace = SRGBColorSpace
  return t
}

// ------------------------------------------------------------------ the materials

/** Bricks in a running bond with recessed mortar, each brick its own shade, with chipped edges, soot and rain streaks. */
const brick = (size: number): Painter => {
  const ROWS = 16, PER = 4
  const speck = fbm(64, 3, 11), blotch = fbm(4, 4, 12), streak = fbm(8, 3, 13), chip = fbm(32, 3, 14)
  const palette: Rgb[] = [[0.52, 0.26, 0.18], [0.58, 0.31, 0.21], [0.47, 0.24, 0.17], [0.62, 0.37, 0.25], [0.44, 0.22, 0.16], [0.55, 0.34, 0.25], [0.4, 0.21, 0.16]]
  const mortar = 1.6 / size * ROWS
  return (u, v) => {
    const row = Math.floor(v * ROWS), fy = v * ROWS - row
    const off = row % 2 ? 0.5 : 0
    const bx = u * PER + off, col = Math.floor(bx), fx = bx - col
    const wrapped = ((col % PER) + PER) % PER
    const id = (Math.sin(row * 12.9898 + wrapped * 78.233) * 43758.5453) % 1 + (Math.sin(row * 12.9898 + wrapped * 78.233) * 43758.5453 < 0 ? 1 : 0)
    const edge = Math.min(fx * PER / ROWS * 4, (1 - fx) * PER / ROWS * 4, fy, 1 - fy)
    const ragged = mortar * (0.7 + chip(u, v) * 0.9)
    const inMortar = edge < ragged
    const soot = smooth(0.45, 0.85, streak(u, v * 0.25)) * 0.28
    if (inMortar) {
      const m = 0.6 + speck(u, v) * 0.15
      return { c: scale([m, m * 0.95, m * 0.86], 1 - soot * 0.8), h: 0.1 + speck(u, v) * 0.1, r: 0.95 }
    }
    let c = palette[Math.floor(id * palette.length)]
    c = scale(c, 0.85 + speck(u * 3, v * 3) * 0.3 + (blotch(u, v) - 0.5) * 0.3)
    // A few bricks are burnt dark, a few have a pale bloom of salt.
    if (id > 0.95) c = scale(c, 0.72)
    if (id < 0.05) c = mixRgb(c, [0.75, 0.7, 0.62], 0.35)
    c = scale(c, 1 - soot)
    const pit = speck(u * 4, v * 4) > 0.82 ? 0.12 : 0
    return { c, h: 0.75 + speck(u * 2, v * 2) * 0.2 - pit - smooth(ragged, ragged * 2.2, edge) * -0.0, r: 0.82 + speck(u, v) * 0.12 }
  }
}

/** Board-formed concrete: blotches, fine grain, pits, tie holes, a formwork seam, rain streaks and a crack or two. */
const concrete = (): Painter => {
  const grain = fbm(128, 2, 21), blotch = fbm(4, 5, 22), streak = fbm(6, 3, 23), crackN = fbm(6, 5, 24), pits = fbm(96, 2, 25), boards = fbm(2, 3, 26)
  return (u, v) => {
    let k = 0.62 + (blotch(u, v) - 0.5) * 0.28 + (grain(u, v) - 0.5) * 0.12
    // Faint board marks from the formwork, and one seam where two pours met.
    const plank = Math.floor(v * 6), board = boards(u * 0.3, plank / 6 + 0.01)
    k += (board - 0.5) * 0.06
    const seam = Math.abs(v - 0.5) < 0.004 ? -0.12 : 0
    // Rain: dark streaks running down from the seam.
    const rain = smooth(0.55, 0.85, streak(u * 1.0, v * 0.12)) * smooth(0.5, 0.9, v) * 0.2
    // Tie holes on a grid.
    const tx = (u * 4) % 1, ty = (v * 2 + 0.25) % 1
    const tie = Math.hypot(tx - 0.5, (ty - 0.5) * 0.5) < 0.035
    // Cracks: thin lines where a ridge of noise crosses one level.
    const cr = Math.abs(crackN(u, v) - 0.5) < 0.006 && blotch(u * 2, v * 2) > 0.55
    const pit = pits(u, v) > 0.8
    k = k + seam - rain - (tie ? 0.25 : 0) - (cr ? 0.25 : 0) - (pit ? 0.12 : 0)
    const c: Rgb = [k * 1.02, k, k * 0.95]
    return { c, h: 0.6 + (grain(u, v) - 0.5) * 0.2 + seam - (tie ? 0.4 : 0) - (cr ? 0.35 : 0) - (pit ? 0.2 : 0), r: 0.88 + (grain(u * 2, v * 2) - 0.5) * 0.1 - rain * 0.4 }
  }
}

/** Limestone blocks: pale and warm, each block its own shade, eroded edges, dark weathering under each joint. */
const stone = (): Painter => {
  const grain = fbm(64, 3, 31), blotch = fbm(4, 4, 32), erode = fbm(32, 3, 33), dirt = fbm(8, 3, 34)
  return (u, v) => {
    const ROWS = 4, PER = 2
    const row = Math.floor(v * ROWS), fy = v * ROWS - row
    const bx = u * PER + (row % 2 ? 0.5 : 0), col = Math.floor(bx), fx = bx - col
    const id = ((row * 31 + (((col % PER) + PER) % PER) * 17) % 13) / 13
    const edge = Math.min(fx * 2, 1 - fx * 1 + 0, fy, 1 - fy) * 0 + Math.min(fx / 2, (1 - fx) / 2, fy / 4 * 4 * 0.25, (1 - fy) * 0.25)
    const joint = edge < 0.012 + erode(u, v) * 0.01
    let c: Rgb = mixRgb([0.78, 0.72, 0.6], [0.7, 0.63, 0.5], id)
    c = scale(c, 0.9 + (grain(u, v) - 0.5) * 0.18 + (blotch(u, v) - 0.5) * 0.2)
    // Grime collects just under the top of each block.
    const grime = smooth(0.2, 0, fy) * 0.25 * dirt(u, v)
    c = scale(c, 1 - grime)
    if (joint) return { c: scale(c, 0.55), h: 0.1, r: 0.95 }
    return { c, h: 0.7 + (grain(u * 2, v * 2) - 0.5) * 0.25 - smooth(0.04, 0.0, edge) * 0.3, r: 0.85 }
  }
}

/** Weathered planks: grain along the board, growth rings, knots, a dark seam between boards. */
const wood = (): Painter => {
  const fine = fbm(16, 4, 41), rings = fbm(4, 3, 42), knotN = rng(43), shade = fbm(2, 3, 44)
  const knots = Array.from({ length: 6 }, () => ({ u: knotN(), v: knotN(), r: 0.012 + knotN() * 0.02 }))
  return (u, v) => {
    const BOARDS = 6
    const b = Math.floor(v * BOARDS), fy = v * BOARDS - b
    const tone = 0.85 + ((b * 37) % 7) / 7 * 0.3
    // Stretch the noise along the board for grain.
    const g = fine(u * 0.25 + b * 0.37, v * 3)
    const ring = Math.sin((rings(u * 0.2 + b * 0.1, v * 0.5) * 40 + v * 30) ) * 0.5 + 0.5
    let k = 0.55 + (g - 0.5) * 0.35 + ring * 0.12
    let h = 0.6 + (g - 0.5) * 0.3
    for (const n of knots) {
      const d = Math.hypot((u - n.u + 1.5) % 1 - 0.5, ((v - n.v + 1.5) % 1 - 0.5) * 3)
      if (d < n.r * 2.5) { k -= smooth(n.r * 2.5, n.r * 0.5, d) * 0.3; h -= smooth(n.r * 2.5, 0, d) * 0.2 }
    }
    const seam = fy < 0.04 || fy > 0.96
    const c: Rgb = scale(mixRgb([0.7, 0.52, 0.34], [0.6, 0.55, 0.47], smooth(0.4, 0.8, shade(u, v))), k * tone * 1.55)
    if (seam) return { c: scale(c, 0.35), h: 0.05, r: 1 }
    return { c, h, r: 0.75 + (g - 0.5) * 0.2 }
  }
}

/** Painted steel: dark grey-blue paint, chipped where the rust shows through, rivet lines and scratches. */
const steel = (): Painter => {
  const chip = fbm(8, 5, 51), fine = fbm(128, 2, 52), scratch = fbm(32, 2, 53), runs = fbm(6, 3, 54)
  return (u, v) => {
    const rustAmt = smooth(0.66, 0.74, chip(u, v))
    const rivet = (() => { const rx = (u * 8) % 1, ry = v % 0.5; return Math.hypot(rx - 0.5, (ry - 0.06) * 8) < 0.12 || Math.hypot(rx - 0.5, (ry - 0.44) * 8) < 0.12 })()
    let c: Rgb = scale([0.36, 0.39, 0.43], 0.9 + (fine(u, v) - 0.5) * 0.15)
    const rust: Rgb = mixRgb([0.42, 0.2, 0.08], [0.62, 0.32, 0.12], fine(u * 2, v * 2))
    c = mixRgb(c, rust, rustAmt)
    // Rust stains running down below the chips.
    c = mixRgb(c, [0.38, 0.22, 0.12], smooth(0.6, 0.9, runs(u * 2, v * 0.2)) * 0.3)
    const sc = Math.abs(scratch(u * 0.5, v * 4) - 0.5) < 0.004
    if (sc) c = mixRgb(c, [0.6, 0.6, 0.62], 0.6)
    return { c, h: 0.5 + (rivet ? 0.4 : 0) - rustAmt * 0.15 + (fine(u, v) - 0.5) * 0.04, r: mix(0.45, 0.9, rustAmt) - (sc ? 0.2 : 0) }
  }
}

/** Window glass: nearly clear, with dust settled at the bottom and streaks where rain ran down. */
const glass = (): Painter => {
  const dust = fbm(8, 4, 61), streak = fbm(16, 2, 62)
  return (u, v) => {
    const d = smooth(0.45, 0.8, dust(u, v)) * 0.25 + smooth(0.6, 0.9, streak(u * 2, v * 0.1)) * 0.15
    const k = 1 - d * 0.6
    return { c: [k * 0.92, k * 0.97, k], h: 0.5, r: 0.05 + d * 0.6 }
  }
}

/** Old asphalt: aggregate in a dark binder, pale worn patches, black tar seams, oil stains, cracks. */
const asphalt = (): Painter => {
  const agg = fbm(160, 1, 71), wear = fbm(4, 4, 72), crack = fbm(5, 5, 73), oil = fbm(3, 3, 74)
  return (u, v) => {
    let k = 0.2 + (wear(u, v) - 0.5) * 0.12
    const stone = agg(u, v)
    if (stone > 0.7) k += (stone - 0.7) * 0.9
    k -= smooth(0.6, 0.85, oil(u, v)) * 0.08
    const cr = Math.abs(crack(u, v) - 0.5) < 0.005
    if (cr) k = 0.07
    return { c: [k * 1.02, k, k * 0.97], h: 0.5 + (stone - 0.5) * 0.4 - (cr ? 0.4 : 0), r: 0.9 - smooth(0.6, 0.85, oil(u, v)) * 0.3 }
  }
}

/** Concrete paving slabs, 60 cm square: each slab its own shade, worn edges, dark joints with grit in them. */
const pavers = (): Painter => {
  const grain = fbm(96, 2, 81), blotch = fbm(4, 4, 82), stain = fbm(6, 3, 83)
  return (u, v) => {
    const N = 4, fx = (u * N) % 1, fy = (v * N) % 1
    const id = ((Math.floor(u * N) * 13 + Math.floor(v * N) * 7) % 11) / 11
    const edge = Math.min(fx, 1 - fx, fy, 1 - fy)
    const k = 0.58 + (id - 0.5) * 0.1 + (grain(u, v) - 0.5) * 0.1 + (blotch(u, v) - 0.5) * 0.1 - smooth(0.6, 0.9, stain(u, v)) * 0.12
    if (edge < 0.015) return { c: [0.22, 0.21, 0.2], h: 0.1, r: 1 }
    return { c: [k * 1.03, k, k * 0.94], h: 0.7 + (grain(u, v) - 0.5) * 0.15 - smooth(0.05, 0.015, edge) * 0.2, r: 0.85 }
  }
}

/** Dry grass with bare patches. */
const grass = (): Painter => {
  const blade = fbm(128, 2, 91), patch = fbm(4, 4, 92), tone = fbm(8, 3, 93)
  return (u, v) => {
    const bare = smooth(0.6, 0.75, patch(u, v))
    const g: Rgb = mixRgb([0.3, 0.38, 0.16], [0.52, 0.5, 0.26], tone(u, v))
    const c = mixRgb(scale(g, 0.7 + blade(u, v) * 0.6), [0.42, 0.34, 0.24], bare)
    return { c, h: 0.4 + blade(u, v) * 0.4 * (1 - bare), r: 0.95 }
  }
}

/** Clusters of leaves, light on top of each cluster and dark in the gaps. */
const leaves = (): Painter => {
  const cell = fbm(24, 3, 101), fine = fbm(96, 2, 102)
  return (u, v) => {
    const t = cell(u, v), f = fine(u, v)
    const lit = smooth(0.35, 0.75, t)
    const c: Rgb = scale(mixRgb([0.16, 0.25, 0.09], [0.46, 0.54, 0.22], lit), 0.85 + f * 0.4)
    return { c, h: t * 0.8 + f * 0.2, r: 0.8 }
  }
}

/** Bark: deep fissures running up the trunk. */
const bark = (): Painter => {
  const fiss = fbm(12, 4, 111), fine = fbm(64, 2, 112)
  return (u, v) => {
    const f = fiss(u * 2, v * 0.3)
    const k = 0.22 + f * 0.25 + (fine(u, v) - 0.5) * 0.08
    return { c: [k * 1.15, k * 0.95, k * 0.75], h: f, r: 0.95 }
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

const RECIPES: Record<SurfaceName, { size: number; metres: number; bump: number; make: (size: number) => Painter }> = {
  brick: { size: 1024, metres: 1, bump: 3, make: brick },
  concrete: { size: 1024, metres: 2.4, bump: 2, make: concrete },
  stone: { size: 512, metres: 1.6, bump: 2.5, make: stone },
  wood: { size: 512, metres: 1.2, bump: 2.5, make: wood },
  steel: { size: 512, metres: 1.5, bump: 2, make: steel },
  glass: { size: 256, metres: 2, bump: 0, make: glass },
  asphalt: { size: 1024, metres: 4, bump: 2, make: asphalt },
  pavers: { size: 512, metres: 2.4, bump: 2, make: pavers },
  grass: { size: 512, metres: 3, bump: 2, make: grass },
  leaves: { size: 512, metres: 1.5, bump: 3, make: leaves },
  bark: { size: 256, metres: 1, bump: 3, make: bark },
  facade: { size: 512, metres: 24, bump: 1, make: facade },
}

/** Paints every surface. Takes a moment (about a quarter of a second on a fast PC); the loading screen covers it. */
export function makeSurfaces(renderer: WebGLRenderer): Record<SurfaceName, Surface> {
  const aniso = renderer.capabilities.getMaxAnisotropy()
  const out = {} as Record<SurfaceName, Surface>
  for (const [name, r] of Object.entries(RECIPES) as [SurfaceName, (typeof RECIPES)[SurfaceName]][]) {
    const p = paint(r.size, r.make(r.size))
    const map = canvasTexture(p.color, r.size, true), normalMap = canvasTexture(normals(p, r.bump), r.size, false), roughnessMap = canvasTexture(p.rough, r.size, false)
    for (const t of [map, normalMap, roughnessMap]) t.anisotropy = aniso
    out[name] = { map, normalMap, roughnessMap, metres: r.metres }
  }
  return out
}

/**
 * Lays a material's textures on boxes by their size in metres instead of stretching one copy over each face. "rest" is
 * for the pieces of buildings: their resting position (`aRest`) is added, so the texture runs on unbroken across the
 * pieces of a wall, and stays put on a piece when it falls. "world" and "world-instanced" use where the surface is in
 * the world, for things that never move.
 */
export type BoxMapping = "rest" | "world" | "world-instanced"

export function boxMapped<T extends MeshStandardMaterial>(m: T, metres: number, mapping: BoxMapping): T {
  const where = {
    rest: `vec3 sz = vec3(length(instanceMatrix[0].xyz), length(instanceMatrix[1].xyz), length(instanceMatrix[2].xyz));
        vec3 lp = position * sz + aRest; vec3 an = abs(normal);`,
    world: `vec3 lp = (modelMatrix * vec4(position, 1.0)).xyz; vec3 an = abs(normalize(mat3(modelMatrix) * normal));`,
    "world-instanced": `vec3 lp = (modelMatrix * instanceMatrix * vec4(position, 1.0)).xyz; vec3 an = abs(normalize(mat3(modelMatrix) * mat3(instanceMatrix) * normal));`,
  }[mapping]
  m.onBeforeCompile = (shader) => {
    shader.uniforms.uMetres = { value: metres }
    shader.vertexShader = shader.vertexShader
      .replace("#include <common>", `#include <common>\nuniform float uMetres;\n${mapping === "rest" ? "attribute vec3 aRest;" : ""}`)
      .replace("#include <uv_vertex>", `#include <uv_vertex>
      {
        ${where}
        vec2 buv = an.x > 0.5 ? vec2(lp.z, lp.y) : an.y > 0.5 ? vec2(lp.x, lp.z) : vec2(lp.x, lp.y);
        buv /= uMetres;
        #ifdef USE_MAP
        vMapUv = buv;
        #endif
        #ifdef USE_NORMALMAP
        vNormalMapUv = buv;
        #endif
        #ifdef USE_ROUGHNESSMAP
        vRoughnessMapUv = buv;
        #endif
      }`)
  }
  m.customProgramCacheKey = () => `box-${mapping}`
  return m
}

/** For tests and screenshots: true once a material has been set up by boxMapped. */
export const isBoxMapped = (m: Material) => typeof m.customProgramCacheKey === "function" && m.customProgramCacheKey().startsWith("box-")
