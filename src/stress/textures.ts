// Pixel-art textures drawn by code, one per material. Nothing is loaded from a file or copied from anywhere: each is
// built from noise and simple shapes, so every city can have slightly different bricks and the app stays small.
import { rng } from "./city"

/** Width and height of every texture, in pixels. One texture covers one voxel face. */
export const SIZE_PX = 32

type Rgb = [number, number, number]
type Draw = (x: number, y: number, c: Rgb) => void

const clamp = (v: number) => Math.max(0, Math.min(255, Math.round(v)))
const shade = (c: Rgb, k: number): Rgb => [clamp(c[0] * k), clamp(c[1] * k), clamp(c[2] * k)]
const mix = (a: Rgb, b: Rgb, t: number): Rgb => [clamp(a[0] + (b[0] - a[0]) * t), clamp(a[1] + (b[1] - a[1]) * t), clamp(a[2] + (b[2] - a[2]) * t)]

type Painter = (put: Draw, rand: () => number) => void

/** Grain that wraps round the edges, so tiles join. */
function noiseGrid(rand: () => number) {
  const g = new Float32Array(SIZE_PX * SIZE_PX)
  for (let i = 0; i < g.length; i++) g[i] = rand()
  return (x: number, y: number) => g[((y + SIZE_PX) % SIZE_PX) * SIZE_PX + ((x + SIZE_PX) % SIZE_PX)]
}

export const TEXTURES = {
  asphalt: (put, rand) => {
    const n = noiseGrid(rand)
    for (let y = 0; y < SIZE_PX; y++) for (let x = 0; x < SIZE_PX; x++) {
      let c: Rgb = shade([70, 72, 78], 0.88 + n(x, y) * 0.24)
      if (n(x * 3 + 7, y * 5 + 1) > 0.93) c = shade([150, 150, 150], 0.8 + n(x, y) * 0.3)
      put(x, y, c)
    }
  },
  concrete: (put, rand) => {
    const n = noiseGrid(rand)
    for (let y = 0; y < SIZE_PX; y++) for (let x = 0; x < SIZE_PX; x++) {
      let c: Rgb = shade([178, 178, 172], 0.92 + n(x, y) * 0.14)
      if (n(x + 11, y * 2 + 3) > 0.97) c = shade(c, 0.7)
      // A seam between panels, every 16 pixels, and a faint stain near the bottom.
      if (x % 16 === 0 || y % 16 === 0) c = shade(c, 0.82)
      if (y % 16 > 12) c = shade(c, 0.96)
      put(x, y, c)
    }
  },
  brick: (put, rand) => {
    const mortar: Rgb = [190, 184, 170]
    const bricks: Rgb[] = []
    for (let i = 0; i < 16; i++) bricks.push(shade([168, 78, 58], 0.82 + rand() * 0.36))
    const n = noiseGrid(rand)
    for (let y = 0; y < SIZE_PX; y++) {
      const row = Math.floor(y / 4), offset = row % 2 === 0 ? 0 : 4
      for (let x = 0; x < SIZE_PX; x++) {
        const bx = Math.floor((x + offset) / 8)
        const edge = y % 4 === 3 || (x + offset) % 8 === 7
        put(x, y, edge ? shade(mortar, 0.92 + n(x, y) * 0.12) : shade(bricks[(row * 5 + bx) % 16], 0.94 + n(x, y) * 0.12))
      }
    }
  },
  grass: (put, rand) => {
    const n = noiseGrid(rand)
    for (let y = 0; y < SIZE_PX; y++) for (let x = 0; x < SIZE_PX; x++) {
      let c: Rgb = shade([82, 150, 70], 0.8 + n(x, y) * 0.4)
      if (n(x * 2 + 5, y + 9) > 0.9) c = shade([120, 185, 90], 0.9 + n(x, y) * 0.2)
      put(x, y, c)
    }
  },
  leaves: (put, rand) => {
    const n = noiseGrid(rand)
    for (let y = 0; y < SIZE_PX; y++) for (let x = 0; x < SIZE_PX; x++) {
      const v = n(x, y)
      put(x, y, shade(v < 0.25 ? [34, 90, 40] : v < 0.7 ? [52, 128, 56] : [88, 170, 76], 0.92 + n(y, x) * 0.16))
    }
  },
  /** Worn yellow road paint, with the road showing through here and there. */
  lane: (put, rand) => {
    const n = noiseGrid(rand)
    for (let y = 0; y < SIZE_PX; y++) for (let x = 0; x < SIZE_PX; x++) {
      const worn = n(x, y) > 0.9 || n(x * 2 + 3, y * 2) > 0.94
      put(x, y, worn ? shade([70, 72, 78], 0.9 + n(y, x) * 0.2) : shade([236, 200, 74], 0.94 + n(x + 4, y + 4) * 0.1))
    }
  },
  /** A window: a dark frame, four panes of sky-blue glass with a glint, and a sill. */
  window: (put, rand) => paintWindow(put, rand, false),
  windowLit: (put, rand) => paintWindow(put, rand, true),
  /** Curtain wall for towers: tinted glass in a grid of thin metal mullions. */
  glass: (put, rand) => {
    const n = noiseGrid(rand)
    for (let y = 0; y < SIZE_PX; y++) for (let x = 0; x < SIZE_PX; x++) {
      if (x % 16 === 0 || y % 8 === 0) { put(x, y, shade([58, 66, 76], 0.9 + n(x, y) * 0.2)); continue }
      const t = ((x % 16) + (y % 8)) / 24
      let c: Rgb = mix([70, 120, 150], [140, 190, 215], t * 0.7 + n(x, y) * 0.1)
      // A diagonal glint across each pane.
      if (((x % 16) - (y % 8) * 2 + 32) % 16 < 2) c = mix(c, [235, 245, 250], 0.5)
      put(x, y, c)
    }
  },
  /** Light, glossy paint for car bodies. The car's own colour is multiplied over it. */
  carPaint: (put, rand) => {
    const n = noiseGrid(rand)
    for (let y = 0; y < SIZE_PX; y++) for (let x = 0; x < SIZE_PX; x++) {
      let c: Rgb = shade([244, 244, 244], 0.94 + n(x, y) * 0.06)
      // A bright reflection band along the top and a darker one at the bottom, and a panel seam in the middle.
      if (y >= 4 && y < 8) c = mix(c, [255, 255, 255], 0.9)
      if (y >= 26) c = shade(c, 0.86)
      if (x === 16) c = shade(c, 0.8)
      put(x, y, c)
    }
  },
} satisfies Record<string, Painter>

function paintWindow(put: Draw, rand: () => number, lit: boolean) {
  const n = noiseGrid(rand)
  const frame: Rgb = [52, 50, 56], wall: Rgb = [176, 170, 160]
  for (let y = 0; y < SIZE_PX; y++) for (let x = 0; x < SIZE_PX; x++) {
    const inWindow = x >= 5 && x < 27 && y >= 4 && y < 26
    if (!inWindow) { put(x, y, y >= 26 && y < 28 && x >= 3 && x < 29 ? shade(wall, 1.15) : shade(wall, 0.92 + n(x, y) * 0.14)); continue }
    const bar = x === 15 || x === 16 || y === 14 || y === 15 || x === 5 || x === 26 || y === 4 || y === 25
    if (bar) { put(x, y, frame); continue }
    const pane: Rgb = lit ? mix([255, 214, 120], [255, 240, 170], (y - 4) / 22) : mix([86, 128, 156], [40, 62, 84], (y - 4) / 22)
    put(x, y, (x + y) % 11 < 2 ? mix(pane, [255, 255, 255], lit ? 0.2 : 0.35) : shade(pane, 0.95 + n(x, y) * 0.1))
  }
}

export type TextureName = keyof typeof TEXTURES

/** RGBA pixels for a texture. The seed changes the grain and the brick colours, never the layout. */
export function makeTexture(name: TextureName, seed: number): Uint8ClampedArray {
  const out = new Uint8ClampedArray(SIZE_PX * SIZE_PX * 4)
  const rand = rng(seed * 2654435761 + name.length * 97 + name.charCodeAt(0))
  ;(TEXTURES[name] as Painter)((x, y, c) => {
    const i = (y * SIZE_PX + x) * 4
    out[i] = c[0]; out[i + 1] = c[1]; out[i + 2] = c[2]; out[i + 3] = 255
  }, rand)
  return out
}
