// The traffic lights you can see: a pole at the corners of every crossing with a coloured lamp on top. The lamp shows what
// signals.ts says for that direction of travel; cars follow the same signals in traffic.ts.
import { BoxGeometry, Color, InstancedMesh, Matrix4, MeshBasicMaterial, MeshLambertMaterial, type Scene } from "three"
import { BLOCKS, PERIOD, ROAD, SIZE } from "./city"
import { lightFor, type Light } from "./signals"

export const LIGHT_COLORS: Record<Light, number> = { green: 0x35d07f, yellow: 0xf2c230, red: 0xe5483c }

export interface Pole { x: number; y: number; kx: number; ky: number; axis: "x" | "y" }

/** Where the poles stand, in cells: each crossing gets two for east-west traffic and two for north-south, on the corners just off the road. */
export function signalPoles(): Pole[] {
  const out: Pole[] = []
  const far = ROAD - 0.5
  for (let kx = 0; kx <= BLOCKS; kx++) {
    for (let ky = 0; ky <= BLOCKS; ky++) {
      const x0 = kx * PERIOD, y0 = ky * PERIOD
      const corners: Pole[] = [
        // East-west lamps on the south-west and north-east corners, north-south lamps on the north-west and south-east.
        { x: x0 - 0.5, y: y0 + far + 1, kx, ky, axis: "x" },
        { x: x0 + ROAD + 0.5, y: y0 - 1, kx, ky, axis: "x" },
        { x: x0 - 0.5, y: y0 - 1, kx, ky, axis: "y" },
        { x: x0 + ROAD + 0.5, y: y0 + far + 1, kx, ky, axis: "y" },
      ]
      for (const c of corners) if (c.x > 0.5 && c.x < SIZE - 0.5 && c.y > 0.5 && c.y < SIZE - 0.5) out.push(c)
    }
  }
  return out
}

export interface Lights { update(clock: number): void }

export function buildLights(scene: Scene): Lights {
  const poles = signalPoles()
  const post = new InstancedMesh(new BoxGeometry(1, 1, 1), new MeshLambertMaterial({ color: 0x3b4048 }), poles.length)
  const lamp = new InstancedMesh(new BoxGeometry(0.5, 0.5, 0.5), new MeshBasicMaterial({ color: 0xffffff }), poles.length)
  const m = new Matrix4()
  poles.forEach((p, i) => {
    post.setMatrixAt(i, m.makeScale(0.2, 3.4, 0.2).setPosition(p.x, 1.7, p.y))
    lamp.setMatrixAt(i, m.makeTranslation(p.x, 3.6, p.y))
  })
  post.frustumCulled = false; lamp.frustumCulled = false
  scene.add(post, lamp)
  const c = new Color()
  let lastSecond = -1
  return {
    update(clock) {
      // The lamps only change on the quarter second; no need to recolour them every frame.
      const q = Math.floor(clock * 4)
      if (q === lastSecond) return
      lastSecond = q
      poles.forEach((p, i) => { lamp.setColorAt(i, c.setHex(LIGHT_COLORS[lightFor(p.axis, p.kx, p.ky, clock)])) })
      if (lamp.instanceColor) lamp.instanceColor.needsUpdate = true
    },
  }
}
