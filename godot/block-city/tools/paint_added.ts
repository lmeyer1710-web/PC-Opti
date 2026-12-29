// The surfaces of the materials added to Block City's registry on Dec 29 (scripts/materials.gd, written by
// tools/gen_materials.py). paint_textures.ts calls added() with its own noise and colour helpers and paints these with
// the rest: like them, every one is built from noise and simple shapes, and every one tiles.
// Each recipe's metres is the size of one tile on a wall; size is its pixels (1024: these are seen less than the old
// ones, and it keeps the textures' memory down).

type Rgb = [number, number, number]
interface Texel { c: Rgb; h: number; r: number; m?: number }
type Painter = (u: number, v: number, x: number, y: number) => Texel
type Noise = (u: number, v: number) => number
export interface Helpers {
  fbm: (cells: number, octaves: number, seed: number) => Noise
  fbm2: (across: number, down: number, octaves: number, seed: number) => Noise
  rng: (seed: number) => () => number
  smooth: (a: number, b: number, v: number) => number
  mix: (a: number, b: number, t: number) => number
  mixRgb: (a: Rgb, b: Rgb, t: number) => Rgb
  scale: (a: Rgb, k: number) => Rgb
}
export interface Recipe { size: number; metres: number; bump: number; make: (size: number) => Painter }

/** A hash of a cell, 0 to 1, for giving each unit (block, plank, slate) its own shade. */
const cellId = (a: number, b: number) => { const s = Math.sin(a * 12.9898 + b * 78.233) * 43758.5453; return s - Math.floor(s) }

export function added(H: Helpers): Record<string, Recipe> {
  const { fbm, fbm2, rng, smooth, mix, mixRgb, scale } = H

  /** Courses of units with recessed joints: rows by per units to a tile, running bond, joint width in tile units.
   *  face(u, v, fx, fy, id, edge) paints the unit; the joint takes jointRgb. Returns the texel. */
  const coursed = (rows: number, per: number, joint: number, jointRgb: Rgb, face: (u: number, v: number, fx: number, fy: number, id: number, edge: number) => Texel, bond = 0.5): Painter => {
    const ragged = fbm(64, 4, 909)
    return (u, v) => {
      const row = Math.floor(v * rows), fy = v * rows - row
      const bx = u * per + (row % 2 ? bond : 0), col = Math.floor(bx), fx = bx - col
      const wrapped = ((col % per) + per) % per
      const id = cellId(row, wrapped)
      // Distance to the nearest joint in tile units (along and up are scaled to the same measure).
      const edge = Math.min(fx / per, (1 - fx) / per, fy / rows, (1 - fy) / rows)
      const j = joint * (0.8 + ragged(u, v) * 0.4)
      if (edge < j) {
        const t = edge / j
        return { c: scale(jointRgb, 0.85 + ragged(u * 3, v * 3) * 0.25), h: 0.1 + t * t * 0.2, r: 0.95 }
      }
      return face(u, v, fx, fy, id, edge)
    }
  }

  // ------------------------------------------------------------ metals

  /** Weathering steel: a dense brown-orange patina, darker purple-brown where it is oldest, lighter orange where it
   *  is still forming, a few dark blotches where water sits, and the faint lines of plate edges and bolts. */
  const weathering = (): Painter => {
    const patch = fbm(8, 6, 1001), fine = fbm(256, 3, 1002), run = fbm2(18, 2, 4, 1003), grain = fbm(96, 4, 1004)
    return (u, v) => {
      const p = patch(u, v), f = fine(u, v)
      let c: Rgb = mixRgb([0.36, 0.17, 0.1], [0.58, 0.3, 0.14], smooth(0.3, 0.75, p))
      c = mixRgb(c, [0.28, 0.15, 0.12], smooth(0.75, 0.95, grain(u, v)) * 0.5)
      c = scale(c, 0.86 + (f - 0.5) * 0.3)
      c = scale(c, 1 - smooth(0.6, 0.95, run(u, v)) * 0.25)
      const seam = Math.min(u % 0.5, 0.5 - (u % 0.5)) < 0.003
      const bolt = Math.hypot(((u * 6) % 1) - 0.5, (((v * 2) % 1) - 0.1) * 3) < 0.05
      if (seam) c = scale(c, 0.55)
      return { c, h: 0.5 + (f - 0.5) * 0.25 + (bolt ? 0.35 : 0) - (seam ? 0.2 : 0), r: 0.82 + (f - 0.5) * 0.16, m: 0.05 }
    }
  }

  /** Brushed stainless steel: fine grain along the sheet, long soft reflections, panel joints and a faint film of
   *  fingerprints and water marks. Bare metal throughout. */
  const stainless = (): Painter => {
    const brush = fbm2(3, 480, 2, 1011), patch = fbm(5, 4, 1012), marks = fbm(24, 4, 1013), fine = fbm(384, 2, 1014)
    return (u, v) => {
      const fx = (u * 2) % 1, fy = v % 1
      const edge = Math.min(fx, 1 - fx, fy, 1 - fy)
      if (edge < 0.006) return { c: [0.2, 0.2, 0.21], h: 0.05, r: 0.6, m: 0.6 }
      const k = 0.72 + (brush(u, v) - 0.5) * 0.12 + (patch(u, v) - 0.5) * 0.06 + (fine(u, v) - 0.5) * 0.03
      const mark = smooth(0.68, 0.85, marks(u, v)) * 0.08
      return { c: [k * 0.98, k, k * 1.02], h: 0.6 + (brush(u, v) - 0.5) * 0.03, r: 0.22 + (brush(u, v) - 0.5) * 0.14 + mark, m: 1 }
    }
  }

  /** Copper roofing in standing seams: sheets 0.6 m apart joined by raised seams, the metal weathered from bright
   *  brown through dark bronze to the pale green patina, which gathers first along the seams and where water runs. */
  const copper = (): Painter => {
    const patch = fbm(6, 6, 1021), fine = fbm(256, 3, 1022), run = fbm2(16, 2, 4, 1023), spot = fbm(48, 4, 1024)
    return (u, v) => {
      const SEAMS = 3
      const fx = (u * SEAMS) % 1
      const seamD = Math.min(fx, 1 - fx)
      const seam = smooth(0.03, 0.0, seamD)
      const verd = smooth(0.55, 0.85, patch(u, v) * 0.6 + run(u, v) * 0.4 + seam * 0.3)
      let c: Rgb = mixRgb([0.36, 0.22, 0.15], [0.24, 0.17, 0.13], smooth(0.3, 0.7, spot(u, v)))
      c = mixRgb(c, mixRgb([0.36, 0.6, 0.52], [0.5, 0.7, 0.62], fine(u * 2, v * 2)), verd)
      c = scale(c, 0.86 + (fine(u, v) - 0.5) * 0.22)
      const m = (1 - verd) * 0.75
      return { c, h: 0.4 + seam * 0.55 + (fine(u, v) - 0.5) * 0.03, r: mix(0.42, 0.85, verd), m }
    }
  }

  /** Insulated sandwich panel: a smooth factory-painted steel skin in light grey with shallow micro-ribs, wide panels
   *  meeting at tight joints, a row of fixings along the rails and grime under each joint. */
  const sandwich = (): Painter => {
    const fine = fbm(256, 2, 1031), grime = fbm2(20, 2, 4, 1032), patch = fbm(6, 4, 1033)
    return (u, v) => {
      const PANELS = 2
      const fy = (v * PANELS) % 1
      const joint = Math.min(fy, 1 - fy) < 0.008
      const rib = Math.sin(fy * Math.PI * 2 * 8) * 0.5 + 0.5
      const fix = Math.abs(fy - 0.05) < 0.01 && Math.abs(((u * 8) % 1) - 0.5) < 0.04
      const dirt = smooth(0.55, 0.9, grime(u, v)) * smooth(0.5, 0.0, fy) * 0.18
      const k = 0.68 + (patch(u, v) - 0.5) * 0.05 + (fine(u, v) - 0.5) * 0.02 + rib * 0.03
      let c: Rgb = scale([k * 0.98, k, k * 1.01], 1 - dirt)
      if (joint) c = scale(c, 0.4)
      if (fix) return { c: [0.35, 0.36, 0.38], h: 0.9, r: 0.4, m: 0.6 }
      return { c, h: 0.55 + rib * 0.08 - (joint ? 0.3 : 0), r: 0.45 + dirt * 0.8 + (fine(u, v) - 0.5) * 0.06, m: 0.05 }
    }
  }

  // ------------------------------------------------------------ cement-based

  /** Fibre cement boards: grey-beige, faintly mottled, 1.2 m boards with dark open joints and a screw in each corner. */
  const fibreCement = (): Painter => {
    const mottle = fbm(10, 5, 1041), fine = fbm(384, 2, 1042), stain = fbm2(16, 2, 4, 1043)
    return (u, v) => {
      const fx = (u * 2) % 1, fy = (v * 2) % 1
      const edge = Math.min(fx, 1 - fx, fy, 1 - fy)
      if (edge < 0.008) return { c: [0.12, 0.12, 0.12], h: 0.02, r: 1 }
      const screw = Math.hypot(Math.min(fx, 1 - fx) - 0.04, Math.min(fy, 1 - fy) - 0.04) < 0.006
      const k = 0.58 + (mottle(u, v) - 0.5) * 0.08 + (fine(u, v) - 0.5) * 0.04 - smooth(0.6, 0.92, stain(u, v)) * 0.06
      const c: Rgb = [k * 1.02, k, k * 0.95]
      return { c: screw ? scale(c, 0.6) : c, h: 0.6 + (fine(u, v) - 0.5) * 0.04 - (screw ? 0.1 : 0), r: 0.8 + (fine(u, v) - 0.5) * 0.1 }
    }
  }

  /** Hollow concrete blocks (440 x 215): mid grey, coarse open texture, each block its own shade, flush mortar. */
  const cinderBlock = (): Painter => {
    const coarse = fbm(192, 4, 1051), blotch = fbm(6, 5, 1052), pores = fbm(320, 2, 1053), streak = fbm2(14, 2, 4, 1054)
    // A 2.2 m tile: 5 blocks of 0.44 m across, 10 courses of 0.22 m.
    return coursed(10, 5, 0.0025, [0.62, 0.6, 0.57], (u, v, _fx, _fy, id) => {
      const pore = pores(u, v) > 0.78
      let k = 0.5 + (id - 0.5) * 0.08 + (coarse(u, v) - 0.5) * 0.18 + (blotch(u, v) - 0.5) * 0.1 - (pore ? 0.12 : 0)
      k -= smooth(0.55, 0.92, streak(u, v)) * 0.08
      return { c: [k * 1.0, k * 0.99, k * 0.97], h: 0.7 + (coarse(u, v) - 0.5) * 0.3 - (pore ? 0.25 : 0), r: 0.92 }
    })
  }

  /** Aerated concrete blocks (600 x 200): very pale, fine round pores all over, thin-bed joints barely there. */
  const aac = (): Painter => {
    const pores = fbm(420, 2, 1061), cloud = fbm(8, 4, 1062), fine = fbm(200, 3, 1063)
    return coursed(12, 4, 0.0012, [0.78, 0.77, 0.74], (u, v, _fx, _fy, id) => {
      const p = pores(u, v)
      const pit = p > 0.72 ? smooth(0.72, 0.85, p) : 0
      const k = 0.82 + (id - 0.5) * 0.03 + (cloud(u, v) - 0.5) * 0.04 + (fine(u, v) - 0.5) * 0.04 - pit * 0.18
      return { c: [k, k * 0.99, k * 0.96], h: 0.7 + (fine(u, v) - 0.5) * 0.1 - pit * 0.35, r: 0.95 }
    })
  }

  // ------------------------------------------------------------ clay

  /** Perforated clay blocks seen in a wall (usually rendered over): large orange-brown units with grooved faces for the
   *  render to key into. */
  const clayBlock = (): Painter => {
    const speck = fbm(160, 4, 1071), blotch = fbm(6, 5, 1072)
    return coursed(8, 4, 0.003, [0.7, 0.66, 0.58], (u, v, _fx, fy, id) => {
      const groove = Math.abs(((fy * 9) % 1) - 0.5) > 0.42
      let c: Rgb = mixRgb([0.66, 0.38, 0.24], [0.74, 0.46, 0.3], id)
      c = scale(c, 0.85 + (speck(u, v) - 0.5) * 0.25 + (blotch(u, v) - 0.5) * 0.15 - (groove ? 0.18 : 0))
      return { c, h: 0.7 - (groove ? 0.22 : 0) + (speck(u, v) - 0.5) * 0.08, r: 0.88 }
    })
  }

  /** Calcium silicate (sand-lime) bricks: pale grey-white, very regular, crisp arrises, thin grey joints. */
  const calciumSilicate = (): Painter => {
    const speck = fbm(256, 3, 1081), cloud = fbm(6, 4, 1082), streak = fbm2(16, 2, 4, 1083)
    return coursed(16, 4, 0.0022, [0.55, 0.55, 0.54], (u, v, _fx, _fy, id) => {
      let k = 0.76 + (id - 0.5) * 0.05 + (speck(u, v) - 0.5) * 0.08 + (cloud(u, v) - 0.5) * 0.05
      k -= smooth(0.55, 0.92, streak(u, v)) * 0.1
      return { c: [k * 0.99, k, k * 0.98], h: 0.8 + (speck(u, v) - 0.5) * 0.06, r: 0.84 }
    })
  }

  /** Architectural terracotta: warm buff-pink blocks with moulded fluting, a slight sheen of glaze, crazing and fine
   *  dark joints. */
  const terracotta = (): Painter => {
    const speck = fbm(200, 3, 1091), craze = fbm(40, 5, 1092), cloud = fbm(6, 5, 1093), dirt = fbm2(14, 2, 4, 1094)
    return coursed(4, 2, 0.003, [0.45, 0.38, 0.33], (u, v, fx, fy, id) => {
      const flute = Math.sin(fx * Math.PI * 2 * 6) * 0.5 + 0.5
      const cr = Math.abs(craze(u, v) - 0.5) < 0.004
      let c: Rgb = mixRgb([0.78, 0.56, 0.42], [0.82, 0.64, 0.5], id)
      c = scale(c, 0.86 + flute * 0.1 + (speck(u, v) - 0.5) * 0.12 + (cloud(u, v) - 0.5) * 0.1 - (cr ? 0.15 : 0))
      c = scale(c, 1 - smooth(0.6, 0.92, dirt(u, v)) * smooth(0.4, 0, fy) * 0.25)
      return { c, h: 0.6 + flute * 0.25 - (cr ? 0.08 : 0), r: 0.55 + (speck(u, v) - 0.5) * 0.1 }
    })
  }

  /** Glazed facing brick: white and cream glaze with a gloss, each brick a touch different, thin dark joints, the odd
   *  chipped corner showing the clay body. */
  const glazedTile = (): Painter => {
    const wave = fbm(12, 4, 1101), speck = fbm(256, 2, 1102), chip = fbm(64, 4, 1103)
    return coursed(16, 4, 0.0018, [0.32, 0.31, 0.3], (u, v, _fx, _fy, id, edge) => {
      const ch = edge < 0.0035 && chip(u, v) > 0.86
      if (ch) return { c: [0.62, 0.42, 0.3], h: 0.55, r: 0.9 }
      const k = 0.8 + (id - 0.5) * 0.06 + (speck(u, v) - 0.5) * 0.03
      const c: Rgb = mixRgb([k, k * 0.99, k * 0.95], [k * 0.96, k * 0.98, k], id > 0.7 ? 0.6 : 0)
      return { c, h: 0.8 + (wave(u, v) - 0.5) * 0.04, r: 0.1 + (wave(u, v) - 0.5) * 0.08 }
    })
  }

  /** Rammed earth: horizontal strata of brown, ochre and sandy earth a few centimetres deep, each lift of rammed soil
   *  showing, with small stones, the marks of the formwork ties and soft erosion. */
  const rammedEarth = (): Painter => {
    const strata = fbm2(2, 64, 5, 1111), wobble = fbm(4, 4, 1112), stones = fbm(140, 3, 1113), fine = fbm(320, 2, 1114), erode = fbm2(20, 4, 4, 1115)
    return (u, v) => {
      const s = strata(u, v + wobble(u, v) * 0.02)
      let c: Rgb = mixRgb([0.55, 0.38, 0.25], [0.74, 0.6, 0.42], smooth(0.3, 0.7, s))
      c = mixRgb(c, [0.62, 0.46, 0.34], smooth(0.6, 0.8, wobble(u * 2, v * 2)) * 0.4)
      const lift = Math.abs(((v * 4) % 1)) < 0.01
      const stone = stones(u, v) > 0.8
      if (stone) c = mixRgb(c, [0.5, 0.48, 0.45], 0.7)
      c = scale(c, 0.85 + (fine(u, v) - 0.5) * 0.2 - (lift ? 0.15 : 0))
      const er = smooth(0.6, 0.9, erode(u, v)) * 0.15
      return { c, h: 0.6 + (s - 0.5) * 0.2 + (stone ? 0.2 : 0) - er - (lift ? 0.15 : 0) + (fine(u, v) - 0.5) * 0.08, r: 0.93 }
    }
  }

  /** Marble: white with grey veins wandering across each slab, a soft polish, slabs meeting at fine joints. */
  const marble = (): Painter => {
    const vein = fbm(3, 7, 1121), vein2 = fbm(5, 6, 1122), cloud = fbm(6, 5, 1123), fine = fbm(384, 2, 1124)
    return (u, v) => {
      const fx = (u * 2) % 1, fy = (v * 3) % 1
      const edge = Math.min(fx / 3, (1 - fx) / 3, fy / 2, (1 - fy) / 2)
      if (edge < 0.002) return { c: [0.45, 0.45, 0.45], h: 0.1, r: 0.7 }
      const id = cellId(Math.floor(u * 2), Math.floor(v * 3))
      const a = Math.abs(Math.sin((vein(u + id, v) * 6 + u * 2) * Math.PI))
      const b = Math.abs(Math.sin((vein2(u, v + id) * 8 + v * 3) * Math.PI))
      const vv = smooth(0.06, 0.0, a) * 0.5 + smooth(0.03, 0.0, b) * 0.3
      let k = 0.86 + (cloud(u, v) - 0.5) * 0.06 + (fine(u, v) - 0.5) * 0.02
      const c: Rgb = mixRgb([k, k * 0.99, k * 0.97], [0.42, 0.43, 0.46], vv)
      return { c, h: 0.8, r: 0.18 + vv * 0.1 + (fine(u, v) - 0.5) * 0.05 }
    }
  }

  /** Glass block: square blocks 0.19 m with a wavy pressed pattern in pale green-grey, light falling into each block,
   *  and wide pale mortar joints. */
  const glassBlock = (): Painter => {
    const wave = fbm(8, 3, 1131), fine = fbm(256, 2, 1132)
    return coursed(10, 10, 0.004, [0.72, 0.72, 0.7], (u, v, fx, fy, id) => {
      const ripple = Math.sin((fx + wave(u, v) * 0.3) * Math.PI * 2 * 3) * Math.sin((fy + wave(v, u) * 0.3) * Math.PI * 2 * 3)
      const inner = 1 - smooth(0.35, 0.5, Math.max(Math.abs(fx - 0.5), Math.abs(fy - 0.5)))
      const k = 0.45 + ripple * 0.08 + inner * 0.18 + (id - 0.5) * 0.04 + (fine(u, v) - 0.5) * 0.02
      return { c: [k * 0.9, k, k * 0.98], h: 0.7 + ripple * 0.1 - inner * 0.1, r: 0.08 + (1 - inner) * 0.1 }
    }, 0)
  }

  // ------------------------------------------------------------ timber

  /** Timber faces made of strips glued side by side: glulam and LVL laminations, CLT lamellae. strips: how many to a
   *  tile; tone: the colour; grain: how strong the grain is; cross: alternate strips turned (CLT's face shows end
   *  joints across it). */
  const laminated = (strips: number, tone: Rgb, glue: Rgb, grain: number, seed: number, cross = false): Painter => {
    const g = fbm2(4, 128, 4, seed), rings = fbm2(1, 3, 4, seed + 1), shade = fbm(4, 4, seed + 2), fine = fbm2(24, 384, 2, seed + 3)
    return (u, v) => {
      const s = Math.floor(v * strips), fy = v * strips - s
      const id = cellId(s, seed)
      if (fy < 0.03) return { c: glue, h: 0.4, r: 0.8 }
      const endJoint = cross && Math.abs(((u * 2 + id) % 1) - 0.5) < 0.002
      const gr = g(u + id, v)
      const ring = Math.sin(rings(u + id, v) * 40 + v * 30) * 0.5 + 0.5
      let c = scale(tone, 0.84 + id * 0.18 + (gr - 0.5) * 0.35 * grain + ring * 0.08 * grain + (fine(u, v) - 0.5) * 0.06)
      c = mixRgb(c, scale(tone, 0.8), smooth(0.6, 0.9, shade(u, v)) * 0.3)
      if (endJoint) c = scale(c, 0.5)
      return { c, h: 0.6 + (gr - 0.5) * 0.2 - (endJoint ? 0.2 : 0), r: 0.7 + (gr - 0.5) * 0.15 }
    }
  }

  /** Oak boards: honey-brown with the silver ray flecks of quarter-sawn oak and open pores along the grain. */
  const oak = (): Painter => {
    const g = fbm2(4, 160, 5, 1161), ray = fbm2(40, 6, 3, 1162), pores = fbm2(30, 600, 1, 1163), shade = fbm(4, 4, 1164)
    return (u, v) => {
      const BOARDS = 5
      const b = Math.floor(v * BOARDS), fy = v * BOARDS - b
      if (fy < 0.03) return { c: [0.15, 0.1, 0.07], h: 0.05, r: 1 }
      const id = cellId(b, 7)
      const gr = g(u + id, v)
      let c: Rgb = scale([0.5, 0.34, 0.2], 0.85 + id * 0.25 + (gr - 0.5) * 0.4)
      if (ray(u + id, v) > 0.75) c = mixRgb(c, [0.62, 0.5, 0.36], 0.4)
      if (pores(u, v) > 0.8) c = scale(c, 0.7)
      c = scale(c, 1 - smooth(0.6, 0.9, shade(u, v)) * 0.15)
      return { c, h: 0.6 + (gr - 0.5) * 0.25 - (pores(u, v) > 0.8 ? 0.1 : 0), r: 0.62 + (gr - 0.5) * 0.15 }
    }
  }

  /** Plywood sheets: pale birch-like face veneer with its wide rotary-cut figure, 1.2 m sheets, a few patches (the
   *  football-shaped repairs) and stamp marks. */
  const plywood = (): Painter => {
    const fig = fbm2(2, 8, 5, 1171), fine = fbm2(16, 256, 2, 1172), knot = rng(1173)
    const patches = Array.from({ length: 4 }, () => ({ u: knot(), v: knot() }))
    return (u, v) => {
      const fx = (u * 2) % 1, fy = (v * 2) % 1
      const edge = Math.min(fx, 1 - fx, fy, 1 - fy)
      if (edge < 0.004) return { c: [0.25, 0.2, 0.14], h: 0.05, r: 1 }
      const f = fig(u, v)
      const band = Math.sin(f * 30) * 0.5 + 0.5
      let c: Rgb = scale([0.72, 0.6, 0.44], 0.9 + band * 0.1 + (fine(u, v) - 0.5) * 0.08)
      for (const p of patches) {
        const d = Math.hypot((((u - p.u + 1.5) % 1) - 0.5) * 1.0, (((v - p.v + 1.5) % 1) - 0.5) * 2.5)
        if (d < 0.03) c = scale([0.76, 0.64, 0.46], 1.0)
      }
      return { c, h: 0.6 + (fine(u, v) - 0.5) * 0.05, r: 0.74 + (fine(u, v) - 0.5) * 0.1 }
    }
  }

  /** OSB: big flat strands of pale and golden wood pressed together every which way, darker gaps between them. */
  const osb = (): Painter => {
    const r = rng(1181)
    const N = 900
    const strands = Array.from({ length: N }, () => ({ u: r(), v: r(), a: r() * Math.PI, l: 0.03 + r() * 0.05, w: 0.006 + r() * 0.01, k: 0.75 + r() * 0.4 }))
    // A coarse grid of the strands near each cell, so a texel looks at a handful of them, wrapping round.
    const G = 24
    const grid: number[][] = Array.from({ length: G * G }, () => [])
    strands.forEach((s, i) => {
      for (let dx = -2; dx <= 2; dx++) for (let dy = -2; dy <= 2; dy++) {
        const gx = ((Math.floor(s.u * G) + dx) % G + G) % G, gy = ((Math.floor(s.v * G) + dy) % G + G) % G
        grid[gy * G + gx].push(i)
      }
    })
    const fine = fbm(256, 2, 1182)
    return (u, v) => {
      let best = -1, top = 0
      for (const i of grid[Math.floor(v * G) * G + Math.floor(u * G)]) {
        const s = strands[i]
        let du = u - s.u, dv = v - s.v
        du -= Math.round(du); dv -= Math.round(dv)
        const a = du * Math.cos(s.a) + dv * Math.sin(s.a), b = -du * Math.sin(s.a) + dv * Math.cos(s.a)
        if (Math.abs(a) < s.l && Math.abs(b) < s.w && i > top) { top = i; best = i }
      }
      if (best < 0) return { c: [0.32, 0.22, 0.13], h: 0.3, r: 0.9 }
      const s = strands[best]
      const c: Rgb = scale([0.72, 0.56, 0.34], s.k * (0.92 + (fine(u, v) - 0.5) * 0.15))
      return { c, h: 0.5 + (best / N) * 0.3, r: 0.78 }
    }
  }

  // ------------------------------------------------------------ roofs and insulation

  /** Natural slates: blue-grey, thin and riven with a faint sheen, laid in courses with each slate's lower edge in
   *  shadow and nail holes now and then. */
  const slate = (): Painter => {
    const riven = fbm2(30, 6, 4, 1191), cloud = fbm(6, 5, 1192), moss = fbm(20, 5, 1193), fine = fbm(320, 2, 1194)
    return (u, v) => {
      const ROWS = 8, PER = 4
      const row = Math.floor(v * ROWS), fy = v * ROWS - row
      const bx = u * PER + (row % 2 ? 0.5 : 0), col = Math.floor(bx), fx = bx - col
      const id = cellId(row, ((col % PER) + PER) % PER)
      const side = Math.min(fx, 1 - fx)
      const lap = smooth(0.1, 0.0, fy)
      let c: Rgb = mixRgb([0.24, 0.26, 0.3], [0.3, 0.31, 0.34], id)
      c = scale(c, 0.88 + (riven(u, v) - 0.5) * 0.25 + (cloud(u, v) - 0.5) * 0.1 + (fine(u, v) - 0.5) * 0.05)
      c = mixRgb(c, [0.45, 0.48, 0.36], smooth(0.7, 0.85, moss(u, v)) * lap)
      c = scale(c, (1 - lap * 0.55) * (side < 0.015 ? 0.5 : 1))
      return { c, h: 0.4 + fy * 0.4 - lap * 0.3 + (riven(u, v) - 0.5) * 0.12, r: 0.55 + (riven(u, v) - 0.5) * 0.2, m: 0.05 }
    }
  }

  /** Bitumen roofing membrane: near-black with a mineral-chip cap sheet in grey, rolls lapped every metre with a
   *  bead of melted bitumen at each lap, blistering and ponding stains. */
  const membrane = (): Painter => {
    const chips = fbm(400, 2, 1201), patch = fbm(6, 5, 1202), blister = fbm(30, 4, 1203), stain = fbm(10, 4, 1204)
    return (u, v) => {
      const fy = (v * 2) % 1
      const lap = Math.abs(fy - 0.02) < 0.012
      const ch = chips(u, v)
      let k = 0.2 + (ch > 0.6 ? 0.12 : 0) + (patch(u, v) - 0.5) * 0.06
      k -= smooth(0.6, 0.85, stain(u, v)) * 0.05
      const b = smooth(0.78, 0.9, blister(u, v))
      const c: Rgb = lap ? [0.08, 0.08, 0.08] : [k, k, k * 1.02]
      return { c, h: 0.5 + b * 0.25 + (lap ? 0.15 : 0) + (ch - 0.5) * 0.08, r: lap ? 0.4 : 0.92 }
    }
  }

  /** Stone wool: matted yellow-green-grey fibres, soft and open. */
  const mineralWool = (): Painter => {
    const fibre = fbm2(60, 12, 4, 1211), fibre2 = fbm2(12, 60, 4, 1212), cloud = fbm(6, 4, 1213)
    return (u, v) => {
      const f = fibre(u, v) * 0.5 + fibre2(u, v) * 0.5
      const k = 0.55 + (f - 0.5) * 0.4 + (cloud(u, v) - 0.5) * 0.1
      return { c: [k * 0.95, k * 0.9, k * 0.62], h: 0.5 + (f - 0.5) * 0.5, r: 0.98 }
    }
  }

  /** Expanded polystyrene: bright white beads pressed together, the bead boundaries a faint grey net. */
  const eps = (): Painter => {
    const r = rng(1221)
    const cells = 48
    const pts = Array.from({ length: cells * cells }, () => [r(), r()])
    return (u, v) => {
      const x = u * cells, y = v * cells
      const cx = Math.floor(x), cy = Math.floor(y)
      let d1 = 9, d2 = 9
      for (let dx = -1; dx <= 1; dx++) for (let dy = -1; dy <= 1; dy++) {
        const gx = ((cx + dx) % cells + cells) % cells, gy = ((cy + dy) % cells + cells) % cells
        const p = pts[gy * cells + gx]
        const d = Math.hypot(cx + dx + p[0] - x, cy + dy + p[1] - y)
        if (d < d1) { d2 = d1; d1 = d } else if (d < d2) d2 = d
      }
      const edge = smooth(0.0, 0.12, d2 - d1)
      const k = 0.8 - (1 - edge) * 0.12
      return { c: [k, k, k * 0.99], h: 0.5 + edge * 0.3 - d1 * 0.2, r: 0.9 }
    }
  }

  return {
    weathering_steel: { size: 1024, metres: 2.0, bump: 2.0, make: weathering },
    stainless: { size: 1024, metres: 2.4, bump: 1.0, make: stainless },
    copper: { size: 1024, metres: 1.8, bump: 3.0, make: copper },
    sandwich_panel: { size: 1024, metres: 2.0, bump: 2.0, make: sandwich },
    fibre_cement: { size: 1024, metres: 2.4, bump: 1.5, make: fibreCement },
    cinder_block: { size: 1024, metres: 2.2, bump: 3.0, make: cinderBlock },
    aac: { size: 1024, metres: 2.4, bump: 2.0, make: aac },
    clay_block: { size: 1024, metres: 2.0, bump: 2.5, make: clayBlock },
    calcium_silicate: { size: 1024, metres: 1.0, bump: 3.0, make: calciumSilicate },
    terracotta: { size: 1024, metres: 1.6, bump: 2.5, make: terracotta },
    glazed_tile: { size: 1024, metres: 1.0, bump: 2.0, make: glazedTile },
    rammed_earth: { size: 1024, metres: 2.4, bump: 2.5, make: rammedEarth },
    marble: { size: 1024, metres: 2.4, bump: 1.0, make: marble },
    glass_block: { size: 1024, metres: 2.0, bump: 2.5, make: glassBlock },
    glulam: { size: 1024, metres: 1.2, bump: 2.5, make: () => laminated(8, [0.74, 0.56, 0.36], [0.4, 0.3, 0.18], 1.0, 1141) },
    clt: { size: 1024, metres: 1.6, bump: 2.5, make: () => laminated(10, [0.78, 0.62, 0.42], [0.5, 0.38, 0.24], 0.8, 1151, true) },
    lvl: { size: 1024, metres: 1.0, bump: 2.0, make: () => laminated(24, [0.76, 0.6, 0.4], [0.52, 0.4, 0.25], 0.5, 1156) },
    oak: { size: 1024, metres: 1.2, bump: 3.0, make: oak },
    plywood: { size: 1024, metres: 2.4, bump: 1.5, make: plywood },
    osb: { size: 1024, metres: 1.2, bump: 2.5, make: osb },
    slate: { size: 1024, metres: 1.6, bump: 3.0, make: slate },
    membrane: { size: 1024, metres: 2.0, bump: 2.0, make: membrane },
    mineral_wool: { size: 1024, metres: 0.6, bump: 2.5, make: mineralWool },
    eps: { size: 1024, metres: 0.6, bump: 1.5, make: eps },
  }
}

/** Those of them whose relief is deep enough for the parallax steps (an _h.png of their own). */
export const ADDED_HEIGHT = ["cinder_block", "aac", "clay_block", "calcium_silicate", "terracotta", "glazed_tile", "rammed_earth", "glass_block", "slate", "copper"]
