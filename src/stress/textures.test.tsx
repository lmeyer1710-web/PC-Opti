import { describe, expect, it } from "vitest"
import { SIZE_PX, TEXTURES, makeTexture, type TextureName } from "./textures"

const names = Object.keys(TEXTURES) as TextureName[]
const px = (t: Uint8ClampedArray, x: number, y: number) => { const i = (y * SIZE_PX + x) * 4; return [t[i], t[i + 1], t[i + 2], t[i + 3]] }
const lum = (p: number[]) => 0.3 * p[0] + 0.59 * p[1] + 0.11 * p[2]

describe("pixel textures", () => {
  it("makes every texture the same size, fully opaque, and the same way every time", () => {
    for (const n of names) {
      const a = makeTexture(n, 1), b = makeTexture(n, 1)
      expect(a.length).toBe(SIZE_PX * SIZE_PX * 4)
      expect(Array.from(a)).toEqual(Array.from(b))
      for (let i = 3; i < a.length; i += 4) expect(a[i]).toBe(255)
    }
  })

  it("has real detail in each: not a flat colour", () => {
    for (const n of names) {
      const t = makeTexture(n, 2)
      const set = new Set<number>()
      for (let i = 0; i < t.length; i += 4) set.add((t[i] << 16) | (t[i + 1] << 8) | t[i + 2])
      expect(set.size, n).toBeGreaterThan(4)
    }
  })

  it("varies with the seed, so two cities don't look stamped from one mould", () => {
    expect(Array.from(makeTexture("brick", 1))).not.toEqual(Array.from(makeTexture("brick", 2)))
  })

  it("joins up with itself at the edges, so cubes side by side look continuous", () => {
    for (const n of ["asphalt", "concrete", "brick", "grass"] as const) {
      const t = makeTexture(n, 3)
      let jump = 0
      for (let y = 0; y < SIZE_PX; y++) jump += Math.abs(lum(px(t, 0, y)) - lum(px(t, SIZE_PX - 1, y)))
      expect(jump / SIZE_PX, n).toBeLessThan(40)
    }
  })

  it("brick has mortar lines lighter than the bricks", () => {
    const t = makeTexture("brick", 4)
    const rows: number[] = []
    for (let y = 0; y < SIZE_PX; y++) { let s = 0; for (let x = 0; x < SIZE_PX; x++) s += lum(px(t, x, y)); rows.push(s / SIZE_PX) }
    expect(Math.max(...rows) - Math.min(...rows)).toBeGreaterThan(15)
  })

  it("lane paint is yellow with worn patches of road showing through", () => {
    const t = makeTexture("lane", 5)
    let yellow = 0, dark = 0
    for (let y = 0; y < SIZE_PX; y++) for (let x = 0; x < SIZE_PX; x++) { const [r, g, b] = px(t, x, y); if (r > 180 && g > 150 && b < 120) yellow++; else if (r < 90) dark++ }
    expect(yellow).toBeGreaterThan(SIZE_PX * SIZE_PX * 0.5)
    expect(dark).toBeGreaterThan(0)
  })

  it("windows have bright glass panes inside a darker frame, and the lit version is brighter", () => {
    const w = makeTexture("window", 6), lit = makeTexture("windowLit", 6)
    expect(lum(px(w, 15, 10))).toBeLessThan(lum(px(w, 9, 9)))
    const mean = (t: Uint8ClampedArray) => { let s = 0; for (let i = 0; i < t.length; i += 4) s += 0.3 * t[i] + 0.59 * t[i + 1] + 0.11 * t[i + 2]; return s / (t.length / 4) }
    expect(mean(lit)).toBeGreaterThan(mean(w) + 20)
  })

  it("glass is bluish and car paint is light enough to take a colour tint", () => {
    const g = makeTexture("glass", 7), c = makeTexture("carPaint", 7)
    const avg = (t: Uint8ClampedArray, k: number) => { let s = 0; for (let i = 0; i < t.length; i += 4) s += t[i + k]; return s / (t.length / 4) }
    expect(avg(g, 2)).toBeGreaterThan(avg(g, 0))
    expect(lum([avg(c, 0), avg(c, 1), avg(c, 2)])).toBeGreaterThan(170)
  })
})
