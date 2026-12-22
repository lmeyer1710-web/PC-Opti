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

export function generateCity(seed: number): City {
  const rand = rng(seed)
  const kind = new Uint8Array(SIZE * SIZE)
  const height = new Uint8Array(SIZE * SIZE)
  const tint = new Uint8Array(SIZE * SIZE)
  const trees: { x: number; y: number }[] = []
  const idx = (x: number, y: number) => y * SIZE + x

  for (let y = 0; y < SIZE; y++) {
    for (let x = 0; x < SIZE; x++) {
      const lx = x % PERIOD, ly = y % PERIOD
      const onRoad = x >= BLOCKS * PERIOD || y >= BLOCKS * PERIOD ? true : lx < ROAD || ly < ROAD
      if (onRoad) { kind[idx(x, y)] = KIND.road; continue }
      // A lot is 12 cells wide: a ring of sidewalk round ten cells of building or park.
      kind[idx(x, y)] = lx === ROAD || ly === ROAD || lx === PERIOD - 1 || ly === PERIOD - 1 ? KIND.sidewalk : KIND.building
    }
  }

  // Each lot's inside is four 5-by-5 quarters; some are parks, the rest are buildings of their own height.
  for (let by = 0; by < BLOCKS; by++) {
    for (let bx = 0; bx < BLOCKS; bx++) {
      for (let q = 0; q < 4; q++) {
        const x0 = bx * PERIOD + ROAD + 1 + (q % 2) * 5, y0 = by * PERIOD + ROAD + 1 + Math.floor(q / 2) * 5
        const park = rand() < 0.15
        const h = 3 + Math.floor(rand() * rand() * 12)
        const t = Math.floor(rand() * TINTS)
        for (let y = y0; y < y0 + 5; y++) for (let x = x0; x < x0 + 5; x++) {
          if (park) {
            kind[idx(x, y)] = KIND.park
            if ((x + y) % 3 === 0 && rand() < 0.6) trees.push({ x, y })
          } else { height[idx(x, y)] = h; tint[idx(x, y)] = t }
        }
      }
    }
  }

  const at = (x: number, y: number): Kind => kind[idx(x, y)] as Kind
  const solid = (x: number, y: number) => x < 0 || y < 0 || x >= SIZE || y >= SIZE || kind[idx(x, y)] === KIND.building
  return { size: SIZE, kind, height, tint, trees, at, solid }
}
