// The big buildings of the demolition block. Each is built the way a real one is, as far as boxes allow: columns and
// load-bearing walls carry floor slabs, and the slabs carry whatever stands on them. Every piece has a material, and the
// material decides how it breaks (see MATERIALS in structure.ts) and how much weight its joints carry (support.ts).
// Knock out the columns under a corner and the floors above it have nothing left to stand on.
// The designs are original: proportions and details are made up for this test, not taken from any game or real building.
import { Builder, type Structure } from "./structure"

type At = { x: number; z: number }

/** A concrete floor slab over a rectangle, cut into chunks so it breaks along lines rather than all at once. */
function slab(b: Builder, x0: number, z0: number, w: number, d: number, y: number, t: number, nx: number, nz: number) {
  b.with("concrete", () => {
    for (let i = 0; i < nx; i++) for (let j = 0; j < nz; j++) b.box("board", x0 + (i * w) / nx, y, z0 + (j * d) / nz, w / nx, t, d / nz)
  })
}

/** A column in `segs` stacked pieces, so a charge at its foot can take out the bottom without the whole column. */
function column(b: Builder, x: number, y: number, z: number, sx: number, h: number, sz: number, segs: number) {
  for (let k = 0; k < segs; k++) b.box("post", x, y + (k * h) / segs, z, sx, h / segs, sz)
}

/** Chunks per bay along one side: more, smaller chunks at higher detail levels (more pieces for the physics to carry). */
const chunks = (detail: number) => Math.min(4, 1 + Math.ceil(detail / 2))

/**
 * A seven-storey hotel from the 1920s: a ground floor of concrete columns with glass shop fronts, six storeys of brick
 * walls with tall windows, concrete floors on a column grid, a stone parapet and a sign on a steel frame on the roof.
 * The front (with the shop windows) faces +z.
 */
export function buildHotel(at: At, detail: number, idBase = 20000): Structure {
  const b = new Builder(at, detail, idBase)
  const W = 14.4, D = 10, G = 4.2, H = 3.2, T = 0.4, N = 6, WALL = 0.5
  const xs = [-7.2, -3.6, 0, 3.6, 7.2], zs = [-5, 0, 5]
  const n = chunks(detail)
  const colAt = (c: number, size: number) => Math.min(W / 2 - size, Math.max(-W / 2, c - size / 2))
  const colAtZ = (c: number, size: number) => Math.min(D / 2 - size, Math.max(-D / 2, c - size / 2))

  // Ground floor: a 5 by 3 grid of columns. These hold up everything.
  b.with("concrete", () => { for (const x of xs) for (const z of zs) column(b, colAt(x, 0.8), 0, colAtZ(z, 0.8), 0.8, G, 0.8, 3) }, true)
  // Shop windows in every bay of the front and the two sides, a brick wall at the back.
  b.with("glass", () => {
    for (let i = 0; i < 4; i++) {
      const x0 = xs[i] + (i === 0 ? 0.8 : 0.4), x1 = xs[i + 1] - (i === 3 ? 0.8 : 0.4)
      b.box("board", x0, 0, D / 2 - 0.5, x1 - x0, G, 0.12)
    }
    for (const x of [-W / 2 + 0.34, W / 2 - 0.46]) for (let j = 0; j < 2; j++) {
      const z0 = zs[j] + (j === 0 ? 0.8 : 0.4), z1 = zs[j + 1] - (j === 1 ? 0.8 : 0.4)
      b.box("board", x, 0, z0, 0.12, G, z1 - z0)
    }
  })
  b.with("brick", () => {
    for (let i = 0; i < 4; i++) {
      const x0 = xs[i] + (i === 0 ? 0.8 : 0.4), x1 = xs[i + 1] - (i === 3 ? 0.8 : 0.4)
      const cols = Math.max(2, Math.round((x1 - x0) / 0.95)), rows = 5
      for (let r = 0; r < rows; r++) for (let c = 0; c < cols; c++) b.box("block", x0 + (c * (x1 - x0)) / cols, (r * G) / rows, -D / 2 + 0.15, (x1 - x0) / cols, G / rows, WALL)
    }
  })
  slab(b, -W / 2, -D / 2, W, D, G, T, 4 * n, 2 * n)

  for (let s = 0; s < N; s++) {
    const y0 = G + T + s * (H + T)
    // Interior columns where the grid lines cross inside the building.
    b.with("concrete", () => { for (const x of xs.slice(1, -1)) b.box("post", x - 0.3, y0, -0.3, 0.6, H, 0.6) }, true)
    // Front and back walls: brick piers on the grid lines, a sill wall, a tall window and a lintel in each bay.
    for (const [z, front] of [[D / 2 - WALL, true], [-D / 2, false]] as const) {
      b.with("brick", () => { for (const x of xs) for (let r = 0; r < 4; r++) b.box("block", colAt(x, 0.9), y0 + r * (H / 4), z, 0.9, H / 4, WALL) }, true)
      for (let i = 0; i < 4; i++) {
        const x0 = colAt(xs[i], 0.9) + 0.9, x1 = colAt(xs[i + 1], 0.9), w = x1 - x0
        b.with("brick", () => {
          for (let c = 0; c < 3; c++) { b.box("block", x0 + (c * w) / 3, y0, z, w / 3, 1.0, WALL); b.box("block", x0 + (c * w) / 3, y0 + H - 0.4, z, w / 3, 0.4, WALL) }
        })
        // A steel lintel over the window carries the bricks above it.
        b.with("steel", () => b.box("beam", x0, y0 + H - 0.55, z, w, 0.15, WALL))
        b.with("glass", () => { for (let c = 0; c < 2; c++) b.box("board", x0 + (c * w) / 2, y0 + 1.0, z + (front ? 0.1 : 0.28), w / 2, H - 1.55, 0.12) })
      }
    }
    // The two side walls, between the corner piers.
    for (const x of [-W / 2, W / 2 - WALL]) {
      b.with("brick", () => { for (let r = 0; r < 4; r++) b.box("block", x, y0 + r * (H / 4), -0.45, WALL, H / 4, 0.9) }, true)
      for (const [z0, z1] of [[-D / 2 + WALL, -0.45], [0.45, D / 2 - WALL]]) {
        const d = z1 - z0
        b.with("brick", () => { for (let c = 0; c < 4; c++) { b.box("block", x, y0, z0 + (c * d) / 4, WALL, 1.0, d / 4); b.box("block", x, y0 + H - 0.4, z0 + (c * d) / 4, WALL, 0.4, d / 4) } })
        b.with("steel", () => b.box("beam", x, y0 + H - 0.55, z0, WALL, 0.15, d))
        b.with("glass", () => { for (let c = 0; c < 2; c++) b.box("board", x + 0.19, y0 + 1.0, z0 + 0.2 + (c * (d - 0.4)) / 2, 0.12, H - 1.55, (d - 0.4) / 2) })
      }
    }
    slab(b, -W / 2, -D / 2, W, D, y0 + H, T, 4 * n, 2 * n)
  }
  // A stone parapet round the roof.
  const roof = G + T + N * (H + T)
  b.with("stone", () => {
    for (let i = 0; i < 8; i++) { b.box("block", -W / 2 + (i * W) / 8, roof, D / 2 - 0.6, W / 8, 0.9, 0.6); b.box("block", -W / 2 + (i * W) / 8, roof, -D / 2, W / 8, 0.9, 0.6) }
    for (let j = 0; j < 4; j++) { const z0 = -D / 2 + 0.6 + (j * (D - 1.2)) / 4; b.box("block", -W / 2, roof, z0, 0.6, 0.9, (D - 1.2) / 4); b.box("block", W / 2 - 0.6, roof, z0, 0.6, 0.9, (D - 1.2) / 4) }
  })
  // The sign: two steel posts over the interior columns, a cross bar, and a painted board between them.
  b.with("steel", () => {
    for (const x of [-3.75, 3.45]) b.box("post", x, roof, -0.15, 0.3, 4.6, 0.3)
    b.box("beam", -3.75, roof + 4.6, -0.15, 7.5, 0.3, 0.3)
  })
  b.with("wood", () => { for (let k = 0; k < 4; k++) b.box("board", -3.45 + k * 1.725, roof + 1.4, -0.15, 1.725, 3.2, 0.3) })
  for (const p of b.pieces) if (p.material === "wood" && p.y > roof + 1) p.paint = 0xb3352a
  return b.finish("hotel", "Hotel")
}

/**
 * A ten-storey office tower: a steel frame (columns at every grid point, a steel ring beam at every floor), a concrete
 * core in the middle that carries much of the weight, concrete floors, and a glass curtain wall all round.
 */
export function buildGlassTower(at: At, detail: number, idBase = 30000): Structure {
  const b = new Builder(at, detail, idBase)
  const S = 10.8, H = 3.2, T = 0.4, N = 10, C = 0.4
  const lines = [-5.4, -1.8, 1.8, 5.4]
  const n = chunks(detail)
  const at0 = (c: number) => Math.min(S / 2 - C, Math.max(-S / 2, c - C / 2))
  for (let s = 0; s < N; s++) {
    const y0 = s * (H + T)
    // Perimeter columns.
    b.with("steel", () => {
      for (const x of lines) for (const z of lines) if (Math.abs(x) > 2 || Math.abs(z) > 2) column(b, at0(x), y0, at0(z), C, H, C, 2)
    }, true)
    // The core: four concrete walls round the middle bay.
    b.with("concrete", () => {
      b.box("block", -1.8, y0, -1.8, 3.6, H, 0.4); b.box("block", -1.8, y0, 1.4, 3.6, H, 0.4)
      b.box("block", -1.8, y0, -1.4, 0.4, H, 2.8); b.box("block", 1.4, y0, -1.4, 0.4, H, 2.8)
    }, true)
    // Glass between the perimeter columns, two panes a bay.
    b.with("glass", () => {
      for (let i = 0; i < 3; i++) {
        const a0 = at0(lines[i]) + C, a1 = at0(lines[i + 1]), w = (a1 - a0) / 2
        for (let k = 0; k < 2; k++) {
          b.box("board", a0 + k * w, y0, -S / 2, w, H, 0.1); b.box("board", a0 + k * w, y0, S / 2 - 0.1, w, H, 0.1)
          b.box("board", -S / 2, y0, a0 + k * w, 0.1, H, w); b.box("board", S / 2 - 0.1, y0, a0 + k * w, 0.1, H, w)
        }
      }
    })
    // The floor above: a steel ring beam on the columns, concrete inside it.
    const yf = y0 + H
    b.with("steel", () => {
      for (let i = 0; i < 3; i++) {
        const a0 = -S / 2 + (i * S) / 3, w = S / 3
        b.box("beam", a0, yf, -S / 2, w, T, C); b.box("beam", a0, yf, S / 2 - C, w, T, C)
        b.box("beam", -S / 2, yf, a0 + (i === 0 ? C : 0), C, T, w - (i === 0 || i === 2 ? C : 0)); b.box("beam", S / 2 - C, yf, a0 + (i === 0 ? C : 0), C, T, w - (i === 0 || i === 2 ? C : 0))
      }
    }, true)
    slab(b, -S / 2 + C, -S / 2 + C, S - 2 * C, S - 2 * C, yf, T, 3 * n, 3 * n)
  }
  // A lattice mast on the roof.
  const roof = N * (H + T)
  b.with("steel", () => {
    for (let k = 0; k < 4; k++) { for (const [x, z] of [[-0.6, -0.6], [0.4, -0.6], [-0.6, 0.4], [0.4, 0.4]]) b.box("post", x, roof + k * 1.5, z, 0.2, 1.3, 0.2); b.box("board", -0.6, roof + k * 1.5 + 1.3, -0.6, 1.2, 0.2, 1.2) }
  })
  return b.finish("glass tower", "Office tower")
}

/** A four-level concrete car park: columns on a grid, slab decks, and a low wall round each deck. */
export function buildGarage(at: At, detail: number, idBase = 40000): Structure {
  const b = new Builder(at, detail, idBase)
  const W = 16, D = 12, H = 2.7, T = 0.4, N = 4, C = 0.6
  const xs = [-8, -4, 0, 4, 8], zs = [-6, -2, 2, 6]
  const n = chunks(detail)
  const pos = (c: number, half: number) => Math.min(half - C, Math.max(-half, c - C / 2))
  for (let s = 0; s < N; s++) {
    const y0 = s * (H + T)
    b.with("concrete", () => { for (const x of xs) for (const z of zs) column(b, pos(x, W / 2), y0, pos(z, D / 2), C, H, C, 2) }, true)
    slab(b, -W / 2, -D / 2, W, D, y0 + H, T, 4 * n, 3 * n)
    // The low wall on the deck: along the long sides and the back, open at the front for the ramp.
    // The low wall on the deck, between the columns of the level above: along the long sides and the back, open at the front for the ramp.
    b.with("concrete", () => {
      for (let i = 0; i < 4; i++) {
        const a = pos(xs[i], W / 2) + C, e = pos(xs[i + 1], W / 2), w = (e - a) / 2
        for (let k = 0; k < 2; k++) { b.box("block", a + k * w, y0 + H + T, -D / 2, w, 1, 0.25); b.box("block", a + k * w, y0 + H + T, D / 2 - 0.25, w, 1, 0.25) }
      }
      for (let j = 0; j < 3; j++) { const a = pos(zs[j], D / 2) + C, e = pos(zs[j + 1], D / 2); b.box("block", -W / 2, y0 + H + T, a, 0.25, 1, e - a) }
    })
    // A steel crash barrier along the open end of each deck, between the columns of the level above.
    if (s < N - 1) b.with("steel", () => { for (let j = 0; j < 3; j++) { const a = pos(zs[j], D / 2) + C, e = pos(zs[j + 1], D / 2); b.box("beam", W / 2 - 0.2, y0 + H + T + 0.45, a, 0.12, 0.3, e - a) } })
  }
  return b.finish("garage", "Car park")
}

/**
 * A long brick warehouse: walls of bricks in a running bond with steel lintels over tall windows, and a timber roof of
 * beams across the building and boards along it.
 */
export function buildWarehouse(at: At, detail: number, idBase = 50000): Structure {
  const b = new Builder(at, detail, idBase)
  const L = 15, D = 9, WALL = 0.45, COURSE = 0.5, COURSES = 12, BRICK = 1.0
  // Windows: on each long wall, three openings from course 3 to course 7, with a steel lintel in course 8 that reaches
  // half a metre into the wall on each side, so it bears on the bricks below its ends.
  const windows = [-5, 0, 5].map((c) => [c - 1, c + 1] as const)
  /** One course of bricks along a wall from a to z (a < z), offset by half a brick on odd courses. */
  const course = (a: number, z: number, c: number, put: (u0: number, u1: number) => void) => {
    let u = a
    const first = c % 2 ? BRICK / 2 : BRICK
    for (let k = 0; u < z - 0.01; k++) { const u1 = Math.min(z, u + (k === 0 ? first : BRICK)); put(u, u1); u = u1 }
  }
  const gaps = (n: number) => (n >= 3 && n < 8 ? windows : n === 8 ? windows.map(([a, e]) => [a - 0.5, e + 0.5] as const) : [])
  b.with("brick", () => {
    for (let c = 0; c < COURSES; c++) {
      const y = c * COURSE
      for (const z of [-D / 2, D / 2 - WALL]) course(-L / 2, L / 2, c, (u0, u1) => {
        // Bricks that would fill a window are left out; the ones round its edge are cut to the opening.
        let pieces: [number, number][] = [[u0, u1]]
        for (const [a, e] of gaps(c)) pieces = pieces.flatMap(([p0, p1]) => (p1 <= a || p0 >= e ? [[p0, p1]] : [[p0, Math.min(p1, a)], [Math.max(p0, e), p1]]) as [number, number][])
        for (const [p0, p1] of pieces) if (p1 - p0 > 0.05) b.box("block", p0, y, z, p1 - p0, COURSE, WALL)
      })
      for (const x of [-L / 2, L / 2 - WALL]) course(-D / 2 + WALL, D / 2 - WALL, c + 1, (u0, u1) => b.box("block", x, y, u0, WALL, COURSE, u1 - u0))
    }
  }, true)
  // Glass in the openings, and a steel lintel over each, carrying the bricks above.
  for (const z of [-D / 2, D / 2 - WALL]) for (const [a, e] of windows) {
    b.with("glass", () => { b.box("board", a, 3 * COURSE, z + 0.17, (e - a) / 2, 5 * COURSE, 0.1); b.box("board", a + (e - a) / 2, 3 * COURSE, z + 0.17, (e - a) / 2, 5 * COURSE, 0.1) })
    b.with("steel", () => b.box("beam", a - 0.5, 8 * COURSE, z, e - a + 1, COURSE, WALL), true)
  }
  // The roof: timber beams across the building resting on the long walls, boards along it on top.
  const top = COURSES * COURSE
  b.with("wood", () => {
    for (let i = 0; i < 6; i++) b.box("beam", -L / 2 + 0.6 + i * ((L - 1.6) / 5), top, -D / 2, 0.4, 0.5, D)
    for (let k = 0; k < 6; k++) b.run("board", -L / 2, top + 0.5, -D / 2 + k * (D / 6), L, 0.15, D / 6, true)
  })
  return b.finish("warehouse", "Warehouse")
}

/**
 * A stone church: a nave of thick ashlar walls with tall narrow windows under stone lintels, a timber roof of beams and
 * stepped boards, and a square bell tower at the front with open arches, a bell hung from a beam, and a timber spire.
 * The front (with the door and the tower) faces -z.
 */
export function buildChurch(at: At, detail: number, idBase = 60000): Structure {
  const b = new Builder(at, detail, idBase)
  const W = 10.5, L = 18, T = 0.75, C = 0.75, BLOCK = 1.5, COURSES = 10
  /** One course of blocks along a wall from a to e, offset by half a block on odd courses, leaving out the gaps. */
  const course = (a: number, e: number, c: number, gaps: (readonly [number, number])[], put: (u0: number, u1: number) => void) => {
    let u = a
    for (let k = 0; u < e - 0.01; k++) {
      const u1 = Math.min(e, u + (k === 0 && c % 2 ? BLOCK / 2 : BLOCK))
      let parts: [number, number][] = [[u, u1]]
      for (const [g0, g1] of gaps) parts = parts.flatMap(([p0, p1]) => (p1 <= g0 || p0 >= g1 ? [[p0, p1]] : [[p0, Math.min(p1, g0)], [Math.max(p0, g1), p1]]) as [number, number][])
      for (const [p0, p1] of parts) if (p1 - p0 > 0.05) put(p0, p1)
      u = u1
    }
  }
  // Windows down each long wall from course 2 to course 7, with a lintel in course 8 bearing half a block each side.
  const windows = [-6, -2, 2, 6].map((z) => [z - 0.6, z + 0.6] as const)
  const sideGaps = (c: number) => (c >= 2 && c < 8 ? windows : c === 8 ? windows.map(([a, e]) => [a - 0.45, e + 0.45] as const) : [])
  // A door in the front wall up to course 4, its lintel in course 4; a tall window in the back wall.
  const door = [[-1.1, 1.1] as const], back = [[-0.7, 0.7] as const]
  const frontGaps = (c: number) => (c < 4 ? door : c === 4 ? [[-1.6, 1.6] as const] : [])
  const backGaps = (c: number) => (c >= 2 && c < 8 ? back : c === 8 ? [[-1.2, 1.2] as const] : [])
  b.with("stone", () => {
    for (let c = 0; c < COURSES; c++) {
      const y = c * C
      for (const x of [-W / 2, W / 2 - T]) course(-L / 2, L / 2, c, sideGaps(c), (u0, u1) => b.box("block", x, y, u0, T, C, u1 - u0))
      course(-W / 2 + T, W / 2 - T, c + 1, frontGaps(c), (u0, u1) => b.box("block", u0, y, -L / 2, u1 - u0, C, T))
      course(-W / 2 + T, W / 2 - T, c + 1, backGaps(c), (u0, u1) => b.box("block", u0, y, L / 2 - T, u1 - u0, C, T))
    }
    for (const x of [-W / 2, W / 2 - T]) for (const [a, e] of windows) b.box("block", x, 8 * C, a - 0.45, T, C, e - a + 0.9)
    b.box("block", -1.6, 4 * C, -L / 2, 3.2, C, T)
    b.box("block", -1.2, 8 * C, L / 2 - T, 2.4, C, T)
  }, true)
  b.with("glass", () => {
    for (const x of [-W / 2 + 0.3, W / 2 - 0.42]) for (const [a, e] of windows) b.box("board", x, 2 * C, a, 0.12, 6 * C, e - a)
    b.box("board", -0.7, 2 * C, L / 2 - 0.45, 1.4, 6 * C, 0.12)
  })
  // The roof: beams across on the wall tops, then boards along the nave, each layer narrower, up to a ridge.
  const top = COURSES * C
  b.with("wood", () => {
    for (let i = 0; i < 8; i++) b.box("beam", -W / 2, top, -L / 2 + 0.2 + i * ((L - 0.8) / 7), W, 0.45, 0.4)
    for (let k = 0; k < 5; k++) {
      const w = W * (1 - k * 0.19)
      const n = Math.max(1, Math.round(w / 2.2))
      for (let i = 0; i < n; i++) b.run("board", -w / 2 + (i * w) / n, top + 0.45 + k * 0.5, -L / 2, L, 0.5, w / n, false)
    }
  })
  b.part = "tower"
  // The tower: a square of thick walls in front of the nave, an open arch on each side near the top for the bell.
  const S = 4.5, TC = 24
  const z0 = -L / 2 - S
  const arch = (c: number) => (c >= 18 && c < 22 ? [[-0.8, 0.8] as const] : c === 22 ? [[-1.25, 1.25] as const] : [])
  b.with("stone", () => {
    for (let c = 0; c < TC; c++) {
      const y = c * C
      // Front and back walls of the tower run the full width; the side walls fit between them. The back wall touches the nave.
      course(-S / 2, S / 2, c, c < 4 ? door : c === 4 ? [[-1.6, 1.6] as const] : arch(c), (u0, u1) => b.box("block", u0, y, z0, u1 - u0, C, T))
      course(-S / 2, S / 2, c, arch(c), (u0, u1) => b.box("block", u0, y, z0 + S - T, u1 - u0, C, T))
      for (const x of [-S / 2, S / 2 - T]) course(z0 + T - (z0 + T), S - 2 * T, c + 1, arch(c).map(([a, e]) => [a + (S / 2 - T), e + (S / 2 - T)] as const), (u0, u1) => b.box("block", x, y, z0 + T + u0, T, C, u1 - u0))
    }
    // Lintels over the arches (and the tower door), and a stone cap over the top.
    b.box("block", -1.25, 22 * C, z0, 2.5, C, T); b.box("block", -1.25, 22 * C, z0 + S - T, 2.5, C, T)
    for (const x of [-S / 2, S / 2 - T]) b.box("block", x, 22 * C, z0 + S / 2 - 1.25, T, C, 2.5)
    b.box("block", -1.6, 4 * C, z0, 3.2, C, T)
    for (let i = 0; i < 3; i++) for (let j = 0; j < 3; j++) b.box("block", -S / 2 + (i * S) / 3, TC * C, z0 + (j * S) / 3, S / 3, 0.5, S / 3)
  }, true)
  // A timber belfry floor across the tower at the foot of the arches, and the bell standing on it.
  b.with("wood", () => { for (let i = 0; i < 3; i++) b.box("board", -S / 2 + T, 18 * C - 0.3, z0 + T + (i * (S - 2 * T)) / 3, S - 2 * T, 0.3, (S - 2 * T) / 3) })
  b.with("steel", () => b.box("block", -0.45, 18 * C, z0 + S / 2 - 0.45, 0.9, 0.9, 0.9))
  // A timber spire on the cap, narrowing in steps.
  b.with("wood", () => { for (let k = 0; k < 6; k++) { const w = S * (0.8 - k * 0.13); b.box("board", -w / 2, TC * C + 0.5 + k * 0.9, z0 + S / 2 - w / 2, w, 0.9, w) } })
  b.part = undefined
  for (const p of b.pieces) if (p.material === "steel") p.paint = 0x8a6a3a
  return b.finish("church", "Church")
}

/**
 * A wooden power pole: a tall post in three lengths, a crossarm on top that carries the wires, and, with
 * `transformer`, a steel transformer box bolted to its side. It stands on the ground unfixed, so a blast or falling
 * rubble can bring it down (and the wires with it).
 */
export function buildPole(at: At, detail: number, idBase: number, transformer = false): Structure {
  const b = new Builder(at, detail, idBase)
  const H = 7.6, S = 0.32
  b.with("wood", () => {
    for (let k = 0; k < 3; k++) b.box("post", -S / 2, (k * H) / 3, -S / 2, S, H / 3, S)
    b.box("beam", -1.25, H, -0.09, 2.5, 0.18, 0.18)
  }, true)
  if (transformer) b.with("steel", () => b.box("block", S / 2, 5.2, -0.3, 0.6, 0.8, 0.6))
  for (const p of b.pieces) if (p.material === "steel") p.paint = 0x5f6a66
  return b.finish("pole")
}
