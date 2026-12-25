// Where everything in the demolition block stands. Kept apart from the drawing so the physics thread can build the
// same block without any of the page.
import { buildChurch, buildGarage, buildGlassTower, buildHotel, buildPole, buildWarehouse } from "./buildings"
import { buildBridge, buildCrane, buildCrates, buildFence, buildTank, buildTower, type Material, type Structure } from "./structure"

/** Where everything stands. The big buildings face the open square in the middle, where you start. */
/** Where the power poles stand round the square (see cables.ts), and the one that carries a transformer. */
export const POLES = [{ x: -12, z: -5 }, { x: 4, z: -6 }, { x: 17, z: -6 }, { x: -12, z: 18 }, { x: 7, z: 19 }] as const
export const TRANSFORMER_POLE = 1

export const SITES = {
  hotel: { x: -20, z: -14 },
  glass: { x: 8, z: -24 },
  garage: { x: 27, z: -2 },
  warehouse: { x: -27, z: 13 },
  tower: { x: 11, z: 11 },
  crane: { x: 21, z: -23 },
  church: { x: 2, z: 36 },
} as const

export function layout(detail: number): Structure[] {
  return [
    buildHotel(SITES.hotel, detail),
    buildGlassTower(SITES.glass, detail),
    buildGarage(SITES.garage, detail),
    buildWarehouse(SITES.warehouse, detail),
    buildTower(SITES.tower, detail),
    buildCrane(SITES.crane, detail),
    buildChurch(SITES.church, detail),
    buildTank({ x: 33, z: 12 }, detail),
    buildBridge({ x: -26, z: 31 }, detail),
    buildCrates({ x: -4, z: 13 }, detail),
    buildFence({ x: -12, z: 24 }, detail),
    buildFence({ x: 16, z: 24 }, detail, 8100),
    ...POLES.map((p, k) => buildPole(p, detail, 70000 + k * 100, k === TRANSFORMER_POLE)),
  ]
}

/** How many pieces breaking up may add, per material: hard knocks break big brittle pieces into smaller ones. */
export const SPARE: Partial<Record<Material, number>> = { concrete: 900, brick: 900, stone: 240 }
