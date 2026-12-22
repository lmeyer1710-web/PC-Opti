import { Box3, Mesh, Vector3 } from "three"
import { describe, expect, it } from "vitest"
import { BUILDING_TONES, ROOF_DETAILS, awning, gableRoof, roofDetail, CAR_COLORS, CAR_KINDS, PALETTE, buildingColor, carLook, carModel, personModel } from "./art"

const size = (g: ReturnType<typeof carModel>) => { const b = new Box3().setFromObject(g); return b.getSize(new Vector3()) }

describe("Block City art", () => {
  it("makes three car sizes, longer along x than wide, sitting on the ground", () => {
    const sizes = CAR_KINDS.map((k) => size(carModel(k, CAR_COLORS[0])))
    for (const s of sizes) expect(s.x).toBeGreaterThan(s.z)
    expect(sizes[0].x).toBeLessThan(sizes[1].x)
    expect(sizes[1].x).toBeLessThanOrEqual(sizes[2].x)
    expect(new Box3().setFromObject(carModel("sedan", 0)).min.y).toBeCloseTo(0, 5)
  })
  it("paints the body in the colour asked for and shares materials between cars", () => {
    const a = carModel("hatch", 0xc0392b), b = carModel("hatch", 0xc0392b)
    const body = (a.children[0] as Mesh).material as unknown as { color: { getHex(): number } }
    expect(body.color.getHex()).toBe(0xc0392b)
    expect((b.children[0] as Mesh).material).toBe((a.children[0] as Mesh).material)
  })
  it("gives a car the same look every time", () => {
    expect(carLook(12)).toEqual(carLook(12))
    expect(new Set(Array.from({ length: 30 }, (_, i) => carLook(i).color)).size).toBeGreaterThan(3)
  })
  it("dresses the player in the yellow jacket and everyone else in muted clothes", () => {
    const hex = (p: ReturnType<typeof personModel>) => ((p.children[1] as Mesh).material as unknown as { color: { getHex(): number } }).color.getHex()
    expect(hex(personModel(0, { player: true }))).toBe(PALETTE.jacket)
    expect(hex(personModel(0))).not.toBe(PALETTE.jacket)
    expect(size(personModel(0)).y).toBeGreaterThan(1.8)
  })
  it("darkens roofs and is steady for the same cube", () => {
    expect(buildingColor(0, 3, true, 4, 4).getHex()).not.toBe(BUILDING_TONES[0])
    expect(buildingColor(2, 1, false, 5, 7).getHex()).toBe(buildingColor(2, 1, false, 5, 7).getHex())
  })
  it("lights more windows at night", () => {
    const lit = (night: boolean) => { let n = 0; for (let x = 0; x < 40; x++) for (let y = 0; y < 40; y++) if (buildingColor(0, 1, false, x, y, night).getHex() === PALETTE.window) n++; return n }
    expect(lit(true)).toBeGreaterThan(lit(false))
  })
  it("builds every roof detail with its base on the roof", () => {
    for (const k of ROOF_DETAILS) {
      const b = new Box3().setFromObject(roofDetail(k))
      expect(b.min.y).toBeCloseTo(0, 5)
      expect(b.max.y).toBeGreaterThan(0.4)
    }
  })
  it("makes a gable roof that covers the house and a striped awning of the width asked for", () => {
    const r = new Box3().setFromObject(gableRoof(6, 6, 0xaa5544)).getSize(new Vector3())
    expect(r.x).toBeGreaterThanOrEqual(6)
    expect(r.z).toBeGreaterThanOrEqual(6)
    expect(r.y).toBeGreaterThan(0.5)
    expect(new Box3().setFromObject(awning(3, 0xc0392b)).getSize(new Vector3()).x).toBeCloseTo(3, 5)
  })
})
