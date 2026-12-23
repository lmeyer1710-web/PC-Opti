// The little city for the stress test: a square grid of roads with a block of sidewalk, buildings and parks between them.
// Everything is on a grid of one-unit cells, which is also the size of one voxel.

export const KIND = { road: 0, sidewalk: 1, building: 2, park: 3 } as const
export type Kind = (typeof KIND)[keyof typeof KIND]

/** Cells from one road to the next. */
export const PERIOD = 16
/** Roads are four cells wide: two lanes, one each way. */
export const ROAD = 4
export const BLOCKS = 6
export const SIZE = BLOCKS * PERIOD + ROAD

export interface City {
  size: number
  kind: Uint8Array
  /** Building height in voxels, 0 where there is no building. */
  height: Uint8Array
  /** Which of the building colours each building cell uses. */
  tint: Uint8Array
  trees: { x: number; y: number }[]
  at(x: number, y: number): Kind
  /** True for buildings, and for everything outside the map. */
  solid(x: number, y: number): boolean
}

/** A small seeded random number generator, so the same seed always builds the same city. */
export function rng(seed: number) {
  let a = seed >>> 0
  return () => {
    a = (a + 0x6d2b79f5) >>> 0
    let t = a
    t = Math.imul(t ^ (t >>> 15), t | 1)
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61)
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296
  }
}

export const TINTS = 6

/** How a building cell looks: glass towers downtown, houses with pitched roofs, plain sheds in the works. */
export const STYLE = { tower: 0, house: 1, works: 2 } as const
export type District = "downtown" | "homes" | "works" | "green"

interface Lot { x: number; y: number; w: number; d: number }

/** Splits a rectangle into lots of 3 to 6 cells a side. */
function split(r: Lot, rand: () => number, out: Lot[]) {
  const canX = r.w >= 7, canY = r.d >= 7
  if (!canX && !canY) { out.push(r); return }
  if (rand() < 0.12 && r.w <= 6 && r.d <= 6) { out.push(r); return }
  const alongX = canX && (!canY || (r.w >= r.d ? rand() < 0.75 : rand() < 0.25))
  if (alongX) { const c = 3 + Math.floor(rand() * (r.w - 5)); split({ ...r, w: c }, rand, out); split({ ...r, x: r.x + c, w: r.w - c }, rand, out) }
  else { const c = 3 + Math.floor(rand() * (r.d - 5)); split({ ...r, d: c }, rand, out); split({ ...r, y: r.y + c, d: r.d - c }, rand, out) }
}

export function generateCity(seed: number): City & { districts: District[]; style: Uint8Array } {
  const rand = rng(seed)
  const kind = new Uint8Array(SIZE * SIZE)
  const height = new Uint8Array(SIZE * SIZE)
  const tint = new Uint8Array(SIZE * SIZE)
  const style = new Uint8Array(SIZE * SIZE)
  const trees: { x: number; y: number }[] = []
  const idx = (x: number, y: number) => y * SIZE + x

  for (let y = 0; y < SIZE; y++) {
    for (let x = 0; x < SIZE; x++) {
      const lx = x % PERIOD, ly = y % PERIOD
      const onRoad = x >= BLOCKS * PERIOD || y >= BLOCKS * PERIOD ? true : lx < ROAD || ly < ROAD
      if (onRoad) { kind[idx(x, y)] = KIND.road; continue }
      // A block is 12 cells wide: a ring of sidewalk round ten cells of lots.
      kind[idx(x, y)] = lx === ROAD || ly === ROAD || lx === PERIOD - 1 || ly === PERIOD - 1 ? KIND.sidewalk : KIND.building
    }
  }

  // Each block gets a district: downtown near a random centre of town, a few parks, works out at the edge, homes elsewhere.
  const cx = (BLOCKS - 1) / 2 + (rand() - 0.5) * 2, cy = (BLOCKS - 1) / 2 + (rand() - 0.5) * 2
  const districts: District[] = []
  for (let by = 0; by < BLOCKS; by++) for (let bx = 0; bx < BLOCKS; bx++) {
    const dist = Math.hypot(bx - cx, by - cy) + (rand() - 0.5) * 1.2
    districts.push(rand() < 0.1 ? "green" : dist < 1.7 ? "downtown" : dist > 3.1 && rand() < 0.6 ? "works" : "homes")
  }

  const fillGround = (x0: number, y0: number, w: number, d: number, park: boolean) => {
    for (let y = y0; y < y0 + d; y++) for (let x = x0; x < x0 + w; x++) {
      kind[idx(x, y)] = park ? KIND.park : KIND.sidewalk
      if (park && (x + y) % 4 === 0 && rand() < 0.3) trees.push({ x, y })
    }
  }
  const raise = (x: number, y: number, h: number, t: number, st: number) => { kind[idx(x, y)] = KIND.building; height[idx(x, y)] = h; tint[idx(x, y)] = t; style[idx(x, y)] = st }

  for (let by = 0; by < BLOCKS; by++) for (let bx = 0; bx < BLOCKS; bx++) {
    const district = districts[by * BLOCKS + bx]
    const x0 = bx * PERIOD + ROAD + 1, y0 = by * PERIOD + ROAD + 1
    if (district === "green") { fillGround(x0, y0, 10, 10, true); continue }
    const lots: Lot[] = []
    split({ x: x0, y: y0, w: 10, d: 10 }, rand, lots)
    for (const lot of lots) {
      const { x, y, w, d } = lot
      if (district === "downtown") {
        // Towers with setbacks: the edge of the lot stops lower than the middle.
        const top = 8 + Math.floor(rand() * rand() * 22), base = Math.max(3, Math.floor(top * (0.35 + rand() * 0.3))), t = Math.floor(rand() * 3)
        for (let yy = y; yy < y + d; yy++) for (let xx = x; xx < x + w; xx++) {
          const edge = xx === x || yy === y || xx === x + w - 1 || yy === y + d - 1
          raise(xx, yy, w > 3 && d > 3 && !edge ? top : base, t, STYLE.tower)
        }
      } else if (district === "works") {
        const h = 3 + Math.floor(rand() * 2)
        for (let yy = y; yy < y + d; yy++) for (let xx = x; xx < x + w; xx++) raise(xx, yy, h, 5, STYLE.works)
      } else {
        // Homes: a house with a pitched roof in a yard, or a small garden when the lot is tiny.
        if (w < 4 || d < 4 || rand() < 0.15) { fillGround(x, y, w, d, true); continue }
        fillGround(x, y, w, d, true)
        trees.length -= 0
        const hw = w - 2, hd = d - 2, wall = 2 + Math.floor(rand() * 2), t = 3 + Math.floor(rand() * 2), ridgeAlongX = hw >= hd
        const across = ridgeAlongX ? hd : hw
        for (let yy = 0; yy < hd; yy++) for (let xx = 0; xx < hw; xx++) {
          const i = ridgeAlongX ? yy : xx
          const rise = Math.ceil(across / 2) - Math.min(i, across - 1 - i) - 0
          raise(x + 1 + xx, y + 1 + yy, wall + Math.max(0, Math.ceil(across / 2) - rise) + 1, t, STYLE.house)
        }
      }
    }
  }
  // Trees only where there is still a park underneath.
  for (let i = trees.length - 1; i >= 0; i--) if (kind[idx(trees[i].x, trees[i].y)] !== KIND.park) trees.splice(i, 1)

  const at = (x: number, y: number): Kind => kind[idx(x, y)] as Kind
  const solid = (x: number, y: number) => x < 0 || y < 0 || x >= SIZE || y >= SIZE || kind[idx(x, y)] === KIND.building
  return { size: SIZE, kind, height, tint, trees, at, solid, districts, style }
}
