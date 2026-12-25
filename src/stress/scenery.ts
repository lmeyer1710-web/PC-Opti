// Turns the generated city into things three.js can draw: textured cubes in a handful of instanced meshes.
import {
  BoxGeometry, Color, DataTexture, InstancedMesh, LinearMipmapLinearFilter, Matrix4, MeshLambertMaterial, MeshStandardMaterial, NearestFilter,
  RepeatWrapping, RGBAFormat, Scene, SRGBColorSpace, type Material,
} from "three"
import { boxMapped, type Surface, type SurfaceName } from "./surfaces"
import { KIND, SIZE, STYLE, TINTS, type City } from "./city"
import { makeTexture, SIZE_PX, type TextureName } from "./textures"

const cache = new Map<string, DataTexture>()

/** A crisp pixel-art texture that tiles, from the code-drawn ones in textures.ts. */
export function textureFor(name: TextureName, seed: number): DataTexture {
  const key = `${name}:${seed}`
  let t = cache.get(key)
  if (!t) {
    t = new DataTexture(makeTexture(name, seed), SIZE_PX, SIZE_PX, RGBAFormat)
    t.colorSpace = SRGBColorSpace
    t.wrapS = t.wrapT = RepeatWrapping
    t.magFilter = NearestFilter
    t.minFilter = LinearMipmapLinearFilter
    t.generateMipmaps = true
    t.anisotropy = 4
    t.needsUpdate = true
    cache.set(key, t)
  }
  return t
}

export const cube = new BoxGeometry(1, 1, 1)
const WALL_TINTS = [0xffffff, 0xf4e6d8, 0xe6eef6, 0xf0dede, 0xdde9de, 0xeeeeee].slice(0, TINTS)
const HOUSE_WALLS = [0xe9d8c4, 0xd9a58f, 0xc9d6df, 0xe8dca8]
const ROOFS = [0x6b3f36, 0x4a4f5c, 0x7a4a3a, 0x3f4650]

interface Part { x: number; y: number; z: number; sx: number; sy: number; sz: number; color: number }

export interface Scenery {
  /** 0 by day to 1 at night: lights the lit windows. */
  setNight(n: number): void
}

/** A city cell is about three metres, so the painted surfaces (sized in metres) are laid three times smaller. */
const CELL_METRES = 3

export function buildScenery(scene: Scene, city: City & { style: Uint8Array }, seed: number, surfaces?: Record<SurfaceName, Surface>): Scenery {
  const m4 = new Matrix4()
  const col = new Color()

  const material = (tex: TextureName, extra: Partial<ConstructorParameters<typeof MeshLambertMaterial>[0]> = {}) =>
    new MeshLambertMaterial({ map: textureFor(tex, seed), ...extra })
  /** The detailed surfaces of the demolition block, where they have been painted; the pixel-art ones otherwise. */
  const surface = (name: SurfaceName, fallback: TextureName): Material => {
    const s = surfaces?.[name]
    if (!s) return name === "bark" ? new MeshLambertMaterial({ color: 0xffffff }) : material(fallback)
    return boxMapped(new MeshStandardMaterial({ map: s.map, normalMap: s.normalMap, roughnessMap: s.roughnessMap, roughness: 1, metalness: 0 }), s.metres / CELL_METRES, "world-instanced")
  }

  const make = (parts: Part[], mat: Material, cast: boolean, receive = true) => {
    if (!parts.length) return null
    const mesh = new InstancedMesh(cube, mat, parts.length)
    parts.forEach((p, i) => {
      m4.makeScale(p.sx, p.sy, p.sz).setPosition(p.x, p.y, p.z)
      mesh.setMatrixAt(i, m4)
      mesh.setColorAt(i, col.setHex(p.color))
    })
    mesh.castShadow = cast; mesh.receiveShadow = receive; mesh.frustumCulled = false
    scene.add(mesh)
    return mesh
  }

  // Ground, one flat cube a cell, with the texture for what the cell is.
  const ground: Record<number, Part[]> = { [KIND.road]: [], [KIND.sidewalk]: [], [KIND.building]: [], [KIND.park]: [] }
  for (let y = 0; y < SIZE; y++) for (let x = 0; x < SIZE; x++) {
    const k = city.at(x, y)
    ground[k].push({ x: x + 0.5, y: -0.2, z: y + 0.5, sx: 1, sy: 0.4, sz: 1, color: 0xffffff })
  }
  make(ground[KIND.road], surface("asphalt", "asphalt"), false)
  make(ground[KIND.sidewalk], surface("pavers", "concrete"), false)
  make(ground[KIND.building], surface("concrete", "concrete"), false)
  make(ground[KIND.park], surface("grass", "grass"), false)

  // Dashes down the middle of the roads, in worn yellow paint.
  const dashes: Part[] = []
  for (let y = 0; y < SIZE; y++) for (let x = 0; x < SIZE; x++) {
    if (city.at(x, y) !== KIND.road) continue
    const inV = x % 16 === 2 && x < SIZE - 3 && y % 4 < 2 && (y % 16 >= 4 || y >= 96), inH = y % 16 === 2 && y < SIZE - 3 && x % 4 < 2 && (x % 16 >= 4 || x >= 96)
    if (inV) dashes.push({ x: x + 0.5, y: 0.02, z: y + 0.5, sx: 0.14, sy: 0.04, sz: 1, color: 0xffffff })
    else if (inH) dashes.push({ x: x + 0.5, y: 0.02, z: y + 0.5, sx: 1, sy: 0.04, sz: 0.14, color: 0xffffff })
  }
  make(dashes, material("lane"), false)

  // Buildings, a cube per floor per cell, sorted by which wall it needs. A cube hidden inside is left out.
  const h = (x: number, y: number) => (x < 0 || y < 0 || x >= SIZE || y >= SIZE ? 0 : city.height[y * SIZE + x])
  const groups = { glass: [] as Part[], windows: [] as Part[], windowsLit: [] as Part[], brick: [] as Part[], concrete: [] as Part[], roof: [] as Part[] }
  for (let y = 0; y < SIZE; y++) for (let x = 0; x < SIZE; x++) {
    const t = h(x, y)
    if (!t) continue
    const i = y * SIZE + x, style = city.style[i], tint = city.tint[i]
    // Which cubes of this column are houses' walls, and which are the pitched roof above them.
    for (let l = 0; l < t; l++) {
      if (!(l === t - 1 || h(x - 1, y) <= l || h(x + 1, y) <= l || h(x, y - 1) <= l || h(x, y + 1) <= l)) continue
      const p = { x: x + 0.5, y: l + 0.5, z: y + 0.5, sx: 1, sy: 1, sz: 1, color: 0xffffff }
      const top = l === t - 1
      if (style === STYLE.tower) {
        if (top) groups.roof.push({ ...p, color: 0x7d838c })
        else if (l < 2) groups.concrete.push({ ...p, color: WALL_TINTS[tint] })
        else if (l % 2 === 1) (((x * 7 + y * 13 + l * 5) % 10) < 4 ? groups.windowsLit : groups.windows).push({ ...p, color: WALL_TINTS[tint] })
        else groups.glass.push({ ...p, color: 0xffffff })
      } else if (style === STYLE.house) {
        const roofLayer = l >= 3 || (top && t > 3)
        if (roofLayer || (top && l >= 2 && t <= 3)) groups.roof.push({ ...p, color: ROOFS[(x * 3 + y) % ROOFS.length] })
        else if (l === 1 && (x + y) % 3 === 0) (((x + y * 3) % 5) < 2 ? groups.windowsLit : groups.windows).push({ ...p, color: HOUSE_WALLS[tint % HOUSE_WALLS.length] })
        else groups.brick.push({ ...p, color: tint % 2 ? 0xffffff : 0xe8c8b8 })
      } else {
        if (top) groups.roof.push({ ...p, color: 0x8a8f96 })
        else groups.concrete.push({ ...p, color: 0xd8d8d2 })
      }
    }
  }
  make(groups.glass, material("glass"), true)
  make(groups.windows, material("window"), true)
  const lit = make(groups.windowsLit, material("windowLit", { emissive: new Color(0xffffff), emissiveMap: textureFor("windowLit", seed), emissiveIntensity: 0 }), true)
  make(groups.brick, surface("brick", "brick"), true)
  make(groups.concrete, surface("concrete", "concrete"), true)
  make(groups.roof, surface("concrete", "concrete"), true)

  // Trees.
  const trunks: Part[] = [], leaves: Part[] = []
  for (const t of city.trees) {
    trunks.push({ x: t.x + 0.5, y: 1, z: t.y + 0.5, sx: 0.4, sy: 2, sz: 0.4, color: 0x7a5230 })
    leaves.push({ x: t.x + 0.5, y: 3, z: t.y + 0.5, sx: 2, sy: 2, sz: 2, color: 0xffffff })
  }
  make(trunks, surface("bark", "leaves"), true)
  make(leaves, surface("leaves", "leaves"), true)

  return {
    setNight(n: number) { if (lit) (lit.material as MeshLambertMaterial).emissiveIntensity = n * 1.1 },
  }
}
