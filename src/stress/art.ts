// How Block City looks: the colours, the cars, the people and the buildings' windows. The game (main.ts) calls these and
// owns where things go. Everything is flat-shaded cubes: no textures, no outlines.
import { BoxGeometry, Color, Group, Mesh, MeshLambertMaterial } from "three"

export const PALETTE = {
  sky: 0x11141a,
  ground: 0x1b1e24,
  road: 0x2a2e36,
  laneMark: 0xe8c547,
  sidewalk: 0x3a3f4a,
  park: 0x3f6b46,
  glass: 0x1a2230,
  tyre: 0x0d0f12,
  window: 0xf5d976,
  jacket: 0xf5c518,
} as const

/** Building tones, muted so the yellow cars and the player read against them. */
export const BUILDING_TONES = [0x4a5568, 0x5a6578, 0x6b7280, 0x475569, 0x52525b, 0x5b5f6b] as const

export const CAR_COLORS = [0xf5c518, 0xc0392b, 0x1f8a8a, 0xe5e7eb, 0x2f5d9e, 0xd9731f] as const
export const SKIN_TONES = [0xf1c9a5, 0xd9a577, 0xa8714a, 0x7a4b2e, 0x4e2f1d] as const
export const PEDESTRIAN_CLOTHES = [0x4a5568, 0x5a6578, 0x475569, 0x6b7280, 0x52525b] as const

export type CarKind = "hatch" | "sedan" | "van"
export const CAR_KINDS: readonly CarKind[] = ["hatch", "sedan", "van"]

const cube = new BoxGeometry(1, 1, 1)
const materials = new Map<number, MeshLambertMaterial>()
/** One material per colour, shared by every model, so a crowd of cars does not mean a crowd of materials. */
function material(color: number) {
  let m = materials.get(color)
  if (!m) { m = new MeshLambertMaterial({ color }); materials.set(color, m) }
  return m
}

function part(g: Group, w: number, h: number, d: number, x: number, y: number, z: number, color: number) {
  const m = new Mesh(cube, material(color))
  m.scale.set(w, h, d); m.position.set(x, y, z); m.castShadow = true
  g.add(m)
}

// Length (x, the way it drives), height, width, and where the cabin sits.
const BODY: Record<CarKind, { l: number; h: number; w: number; cabinL: number; cabinX: number; cabinH: number }> = {
  hatch: { l: 1.9, h: 0.65, w: 1.0, cabinL: 1.0, cabinX: -0.1, cabinH: 0.5 },
  sedan: { l: 2.4, h: 0.65, w: 1.1, cabinL: 1.2, cabinX: -0.2, cabinH: 0.5 },
  van: { l: 2.6, h: 1.0, w: 1.2, cabinL: 2.0, cabinX: -0.2, cabinH: 0.7 },
}

/** A car pointing along +x with its wheels on y = 0. Three sizes, any colour. */
export function carModel(kind: CarKind, color: number): Group {
  const b = BODY[kind]
  const g = new Group()
  g.name = `car-${kind}`
  const lift = 0.2
  part(g, b.l, b.h, b.w, 0, lift + b.h / 2, 0, color)
  part(g, b.cabinL, b.cabinH, b.w - 0.15, b.cabinX, lift + b.h + b.cabinH / 2, 0, PALETTE.glass)
  // The roof is the body colour again, a thin lid over the glass.
  part(g, b.cabinL, 0.08, b.w - 0.1, b.cabinX, lift + b.h + b.cabinH + 0.04, 0, color)
  const wheelX = b.l / 2 - 0.4
  for (const sx of [-wheelX, wheelX]) for (const sz of [-1, 1]) part(g, 0.45, 0.45, 0.18, sx, 0.225, sz * (b.w / 2), PALETTE.tyre)
  // Headlights at the front (+x), tail lights at the back.
  for (const sz of [-1, 1]) {
    part(g, 0.06, 0.14, 0.2, b.l / 2 + 0.01, lift + 0.4, sz * (b.w / 2 - 0.2), PALETTE.window)
    part(g, 0.06, 0.14, 0.2, -b.l / 2 - 0.01, lift + 0.4, sz * (b.w / 2 - 0.2), 0x8a1f1f)
  }
  return g
}

/** Pick a body kind and colour from a number, the same answer every time, so a car keeps its look. */
export function carLook(id: number): { kind: CarKind; color: number } {
  const n = Math.abs(Math.floor(id))
  return { kind: CAR_KINDS[n % CAR_KINDS.length], color: CAR_COLORS[(n * 7 + 3) % CAR_COLORS.length] }
}

/** Four cubes: legs, body, head and arms. The player wears the yellow jacket so they read from above. */
export function personModel(tone: number, opts: { player?: boolean; clothes?: number } = {}): Group {
  const g = new Group()
  g.name = opts.player ? "player" : "pedestrian"
  const jacket = opts.player ? PALETTE.jacket : (opts.clothes ?? PEDESTRIAN_CLOTHES[0])
  const skin = SKIN_TONES[Math.abs(Math.floor(tone)) % SKIN_TONES.length]
  part(g, 0.5, 0.8, 0.35, 0, 0.4, 0, 0x2b3240)
  part(g, 0.6, 0.8, 0.4, 0, 1.2, 0, jacket)
  part(g, 0.2, 0.7, 0.2, 0, 1.15, 0.32, jacket)
  part(g, 0.2, 0.7, 0.2, 0, 1.15, -0.32, jacket)
  part(g, 0.45, 0.45, 0.45, 0, 1.85, 0, skin)
  return g
}

/**
 * The colour of one cube of a building. Roofs are darker; on most floors a window band is lit warm (day or night) or left
 * dark glass. `night` raises the share of lit windows. Deterministic from the position so it never flickers.
 */
export function buildingColor(tint: number, layer: number, top: boolean, x: number, y: number, night = false): Color {
  const base = new Color(BUILDING_TONES[Math.abs(tint) % BUILDING_TONES.length])
  if (top) return base.multiplyScalar(0.7)
  if (layer % 2 === 1 && (x + y) % 3 !== 0) {
    const lit = ((x * 31 + y * 17 + layer * 13) % 10) / 10 < (night ? 0.55 : 0.3)
    return new Color(lit ? PALETTE.window : PALETTE.glass)
  }
  return base
}

// Details that sit on top of a building. Each is a small group of cubes, centred on x and z, with its base on y = 0, so
// the game places it on a roof or over a door.
export type RoofDetailKind = "ac" | "antenna" | "water-tank" | "stair-hut"
export const ROOF_DETAILS: readonly RoofDetailKind[] = ["ac", "antenna", "water-tank", "stair-hut"]

export function roofDetail(kind: RoofDetailKind): Group {
  const g = new Group()
  g.name = `roof-${kind}`
  switch (kind) {
    case "ac":
      part(g, 0.9, 0.5, 0.6, 0, 0.25, 0, 0x8b929c)
      part(g, 0.5, 0.06, 0.5, 0, 0.53, 0, 0x5b616b)
      break
    case "antenna":
      part(g, 0.12, 2.2, 0.12, 0, 1.1, 0, 0x9aa1ab)
      part(g, 0.7, 0.08, 0.08, 0, 1.8, 0, 0x9aa1ab)
      part(g, 0.14, 0.14, 0.14, 0, 2.25, 0, 0xc0392b)
      break
    case "water-tank":
      part(g, 0.18, 0.8, 0.18, -0.4, 0.4, -0.4, 0x6b4f33); part(g, 0.18, 0.8, 0.18, 0.4, 0.4, 0.4, 0x6b4f33)
      part(g, 1.1, 0.9, 1.1, 0, 1.25, 0, 0x7a5a3a)
      break
    case "stair-hut":
      part(g, 1.4, 1.0, 1.2, 0, 0.5, 0, 0x6b7280)
      part(g, 0.4, 0.7, 0.05, 0, 0.35, 0.62, PALETTE.glass)
      break
  }
  return g
}

/** A pitched roof for a house, built from stepped slabs so it stays cubes. `w` and `d` are the house's footprint in voxels; the ridge runs along x. */
export function gableRoof(w: number, d: number, color: number): Group {
  const g = new Group()
  g.name = "gable-roof"
  const steps = Math.max(1, Math.floor(d / 2))
  for (let i = 0; i < steps; i++) {
    const depth = d - i * 2
    if (depth <= 0) break
    part(g, w + 0.3, 0.5, depth + 0.3, 0, 0.25 + i * 0.5, 0, i === steps - 1 ? new Color(color).multiplyScalar(0.85).getHex() : color)
  }
  return g
}

/** A shop awning over a door: a flat slab sloping down at the front, in a stripe of two colours. */
export function awning(w: number, color: number): Group {
  const g = new Group()
  g.name = "awning"
  const stripes = Math.max(2, Math.round(w / 0.5))
  for (let i = 0; i < stripes; i++) part(g, w / stripes, 0.12, 0.9, -w / 2 + (i + 0.5) * (w / stripes), 0.06, 0.45, i % 2 === 0 ? color : 0xe5e7eb)
  return g
}
