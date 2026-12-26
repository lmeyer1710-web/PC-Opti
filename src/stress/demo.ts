// Demolition: a city block late on a hazy afternoon, with a seven-storey hotel, a glass office tower, a concrete car park,
// a brick warehouse and some smaller timber pieces. Place charges and set them off. Nothing is scripted: buildings come
// down because the physics in rubble.ts and the load paths in support.ts say they must. Take out the columns under a
// building and what they held falls; glass bursts, brick crumbles, concrete breaks in slabs, steel bends and sparks.
import {
  ACESFilmicToneMapping, BackSide, BoxGeometry, Color, DirectionalLight, DoubleSide, Float32BufferAttribute, FogExp2, HemisphereLight,
  InstancedBufferAttribute, InstancedMesh, Matrix4, Mesh, MeshBasicMaterial, MeshStandardMaterial, type MeshStandardMaterialParameters, PCFSoftShadowMap, PerspectiveCamera,
  PlaneGeometry, PMREMGenerator, PointLight, Quaternion, Raycaster, Scene, SphereGeometry, Vector2, Vector3, type Material as ThreeMaterial,
  type WebGLRenderer,
} from "three"
import { POLES, SITES, SPARE, layout } from "./layout"
import { caught } from "./chain"
import { Cables } from "./cables"
import { Fires } from "./fire"
import { Fx } from "./fx"
import { useHeightFog } from "./fog"
import { debrisCap, settingsFor, type DebrisSetting, type LoadSettings } from "./load"
import { createEffects } from "./post"
import { RENDER_PRESETS, type RenderPreset } from "./upscale"
import { makeWorld, type PhysicsWorld, type ThreadSetting } from "./physics-host"
import { boxMapped, makeSurfaces, type BoxMapping, type Surface, type SurfaceName } from "./surfaces"
import { materialOf, type Material, type Piece, type Structure, standing } from "./structure"

export { SITES }

export const MAX_CHARGES = 8
/** Seconds between charges going off when you set them all off. */
const FUSE_GAP = 0.45

/** More, smaller pieces as the load level goes up. */
export const detailFor = (level: number) => 1 + Math.floor((Math.min(30, Math.max(1, level)) - 1) / 7)

export interface DemoInfo {
  chargesLeft: number
  maxCharges: number
  /** Pieces in the yard, separate rigid bodies, and joints still holding. */
  pieces: number
  bodies: number
  joints: number
  debris: DebrisSetting
  debrisCap: number
  detail: number
  /** Threads the physics is using now (1: the page's own), the most it may use, and the setting that chose that. */
  threads: number
  threadsMax: number
  threadSetting: string
  /** The render-scale choice (see RENDER_PRESETS in upscale.ts). */
  render: RenderPreset
}

/**
 * Where each frame's processor time goes on the page's own thread, averaged over the last second, with the slowest
 * frame in it: for measuring frame pacing (set on window.__stressPerf, outside the HUD so it costs no redraws).
 */
export interface FramePerf { physicsMs: number; drawSyncMs: number; effectsMs: number; renderMs: number; frameMs: number; worstMs: number; frames: number; threads: number }

interface Charge { x: number; y: number; z: number; mesh: Mesh }
interface Burst { age: number; light: PointLight }

export interface Demo {
  frame(dt: number, level: number): void
  /** Starts the yard again. Detail (how many pieces each wall and floor is cut into) follows the load level. */
  reset(level: number): void
  detonate(): void
  /** Off, Light, Normal, Heavy or Auto (follows the load level). */
  cycleDebris(): DebrisSetting
  /** Draws smaller and upscales, or blends frames over time (see upscale.ts). */
  setRenderPreset(p: RenderPreset): void
  /** Where the physics runs. Builds the block again, since the physics starts over. */
  setThreads(t: ThreadSetting, level: number): void
  status(): string
  /** The same numbers as status(), for the HUD. */
  info(): DemoInfo
  /** Whether anything has been set off since the last reset. */
  fired(): boolean
  resize(): void
  /** Sets charges at the foot of one building's columns and sets them off, for screenshots and the docs. */
  script(which: string): void
}

/** About one window in four has its lights on (the same ones every time). */
/** The colour of a lit room: warm white, a little brighter in some rooms than others. */
const warm = new Color(1, 0.93, 0.8)
const lit = (id: number) => ((id * 2246822519) >>> 0) % 100 < 26
const jitter = (id: number) => 0.88 + (((id * 2654435761) >>> 0) % 1000) / 1000 * 0.22

export function createDemo(renderer: WebGLRenderer, canvas: HTMLCanvasElement, painted?: Record<SurfaceName, Surface>): Demo {
  const scene = new Scene()
  const camera = new PerspectiveCamera(55, 1, 0.3, 700)
  const reduced = matchMedia("(prefers-reduced-motion: reduce)").matches
  const surfaces = painted ?? makeSurfaces(renderer)

  // ---------------------------------------------------------------- light and air
  // Late afternoon through haze: a low warm sun behind the buildings from where you start, warm fill from the sky,
  // and thick golden air that swallows the far side of the city.
  const HAZE = new Color(0xc9ad86)
  useHeightFog()
  scene.fog = new FogExp2(HAZE, 0.0075)
  const sunDir = new Vector3(-0.35, 0.36, -0.86).normalize()
  const sky = new HemisphereLight(0xf0d2a6, 0x4a3d30, 0.9)
  const sun = new DirectionalLight(0xffcf96, 4.1)
  sun.castShadow = true
  sun.shadow.camera.left = -55; sun.shadow.camera.right = 55; sun.shadow.camera.top = 55; sun.shadow.camera.bottom = -55
  sun.shadow.camera.near = 10; sun.shadow.camera.far = 400
  sun.shadow.bias = -0.0004; sun.shadow.normalBias = 0.04
  scene.add(sky, sun, sun.target)
  renderer.shadowMap.type = PCFSoftShadowMap

  // The sky: a dome that runs from haze at the horizon to a pale warm blue overhead, with the sun's glow in it.
  const dome = new SphereGeometry(600, 48, 24)
  const dc: number[] = [], dp = dome.attributes.position, tmp = new Vector3(), top = new Color(0x7f93a6), glow = new Color(0xffe2b0)
  for (let i = 0; i < dp.count; i++) {
    tmp.set(dp.getX(i), dp.getY(i), dp.getZ(i)).normalize()
    const up = Math.max(0, tmp.y)
    const c = HAZE.clone().lerp(top, Math.pow(up, 0.55))
    const s = Math.max(0, tmp.dot(sunDir))
    c.lerp(glow, Math.pow(s, 12) * 0.9 + Math.pow(s, 3) * 0.15)
    dc.push(c.r, c.g, c.b)
  }
  dome.setAttribute("color", new Float32BufferAttribute(dc, 3))
  const skyMesh = new Mesh(dome, new MeshBasicMaterial({ vertexColors: true, side: BackSide, fog: false, depthWrite: false }))
  scene.add(skyMesh)
  const sunDisc = new Mesh(new SphereGeometry(14, 16, 8), new MeshBasicMaterial({ color: 0xfff1d0, fog: false }))
  sunDisc.position.copy(sunDir).multiplyScalar(560)
  scene.add(sunDisc)
  // Reflections for glass and steel come from the same sky.
  const pmrem = new PMREMGenerator(renderer)
  const envScene = new Scene()
  envScene.add(new Mesh(dome, skyMesh.material))
  const envSun = new Mesh(new SphereGeometry(30, 8, 8), new MeshBasicMaterial({ color: new Color(6, 5, 3.6) }))
  envSun.position.copy(sunDir).multiplyScalar(500)
  envScene.add(envSun)
  scene.environment = pmrem.fromScene(envScene, 0.04).texture
  pmrem.dispose()

  // ---------------------------------------------------------------- materials
  const standard = (name: SurfaceName, extra: MeshStandardMaterialParameters = {}, mapping: BoxMapping = "rest") => {
    const s: Surface = surfaces[name]
    const m = new MeshStandardMaterial({ map: s.map, normalMap: s.normalMap, roughnessMap: s.roughnessMap, roughness: 1, metalness: 0, ...extra })
    m.normalScale.set(1.2, 1.2)
    return boxMapped(m, s.metres, mapping)
  }
  /**
   * Windows with the lights on inside: a glass piece whose colour is above white glows warm by the amount it is above
   * (the rest of the glass stays as it was). Rooms lit here and there make the buildings look lived in, and the glow
   * blooms at higher load levels.
   */
  const litWindows = (m: MeshStandardMaterial) => {
    const before = m.onBeforeCompile
    m.onBeforeCompile = (shader, r) => {
      before.call(m, shader, r)
      shader.fragmentShader = shader.fragmentShader.replace("#include <emissivemap_fragment>", "#include <emissivemap_fragment>\n#ifdef USE_COLOR\n  totalEmissiveRadiance += max(vColor.rgb - vec3(0.9, 0.85, 0.75), 0.0) * vec3(2.2, 1.7, 1.1) * step(1.02, vColor.r);\n#endif")
    }
    const key = m.customProgramCacheKey.bind(m)
    m.customProgramCacheKey = () => `${key()}-lit`
    return m
  }
  const PIECE_MATS: Record<Material, () => MeshStandardMaterial> = {
    wood: () => standard("wood"),
    stone: () => standard("stone"),
    brick: () => standard("brick"),
    concrete: () => standard("concrete"),
    steel: () => standard("steel", { metalness: 0.3, envMapIntensity: 1 }),
    glass: () => litWindows(standard("glass", { color: 0x9db8c4, metalness: 0.3, roughness: 1, transparent: true, opacity: 0.42, depthWrite: false, envMapIntensity: 1.6, side: DoubleSide })),
  }

  // ---------------------------------------------------------------- the ground and what stands round the block
  const ground = new Mesh(new PlaneGeometry(900, 900), standard("asphalt", {}, "world"))
  ground.rotation.x = -Math.PI / 2
  ground.receiveShadow = true
  scene.add(ground)
  const decor = new Map<SurfaceName, { x: number; y: number; z: number; sx: number; sy: number; sz: number; rot?: number }[]>()
  const put = (s: SurfaceName, b: { x: number; y: number; z: number; sx: number; sy: number; sz: number; rot?: number }) => { const l = decor.get(s); if (l) l.push(b); else decor.set(s, [b]) }
  // Pavement round every big building and across the square; white lines on the roads between.
  for (const [site, w, d] of [[SITES.hotel, 14.4, 10], [SITES.glass, 10.8, 10.8], [SITES.garage, 16, 12], [SITES.warehouse, 15, 9]] as const) put("pavers", { x: site.x, y: 0.01, z: site.z, sx: w + 6, sy: 0.02, sz: d + 6 })
  put("pavers", { x: 2, y: 0.01, z: 6, sx: 26, sy: 0.02, sz: 22 })
  put("pavers", { x: SITES.church.x, y: 0.01, z: SITES.church.z - 2.25, sx: 16.5, sy: 0.02, sz: 28.5 })
  for (let k = -6; k <= 6; k++) { put("concrete", { x: k * 7, y: 0.012, z: -5.5, sx: 3, sy: 0.01, sz: 0.18 }); put("concrete", { x: 14.5, y: 0.012, z: k * 7, sx: 0.18, sy: 0.01, sz: 3 }) }
  // Grass verges outside the block, trees along them, and broken kerbs.
  let ps = 4242
  const pr = () => { ps = (ps * 1664525 + 1013904223) >>> 0; return ps / 4294967296 }
  for (const [x, z, sx, sz] of [[-46, 0, 14, 90], [48, 0, 14, 90], [-23.5, 40, 33, 12], [25.5, 40, 29, 12], [0, -46, 80, 12]] as const) put("grass", { x, y: 0.015, z, sx, sy: 0.03, sz })
  for (let n = 0; n < 46; n++) {
    const side = n % 4, t = (pr() - 0.5) * 80
    const [x, z] = side === 0 ? [-44 + pr() * 6, t] : side === 1 ? [45 + pr() * 6, t] : side === 2 ? [t, 38 + pr() * 6] : [t, -44 - pr() * 6]
    const h = 3.5 + pr() * 3
    // Leave the churchyard clear.
    if (Math.abs(x - SITES.church.x - 2) < 10 && z > 20) continue
    put("bark", { x, y: h / 2, z, sx: 0.45, sy: h, sz: 0.45 })
    for (const [dy, w] of [[h - 0.3, 3.6], [h + 0.9, 2.8], [h + 2, 1.8]] as const) put("leaves", { x: x + (pr() - 0.5) * 0.6, y: dy, z: z + (pr() - 0.5) * 0.6, sx: w, sy: 1.5, sz: w * (0.8 + pr() * 0.4), rot: pr() * 3 })
  }
  // The city beyond, fading into the haze.
  for (let n = 0; n < 150; n++) {
    const a = pr() * Math.PI * 2, d = 95 + pr() * 170, h = 12 + pr() * pr() * 70, w = 10 + pr() * 16
    put("facade", { x: Math.cos(a) * d, y: h / 2, z: Math.sin(a) * d, sx: w, sy: h, sz: 8 + pr() * 14, rot: Math.round(pr() * 3) * (Math.PI / 2) + (pr() - 0.5) * 0.3 })
  }
  const cube = new BoxGeometry(1, 1, 1)
  const wet: Mesh[] = [ground]
  for (const [s, list] of decor) {
    const mesh = new InstancedMesh(cube, standard(s, s === "leaves" ? { color: 0xd8dcc0 } : {}, "world-instanced"), list.length)
    if (s === "pavers") wet.push(mesh)
    const m4 = new Matrix4(), q = new Quaternion(), up = new Vector3(0, 1, 0)
    list.forEach((b, i) => { m4.compose(new Vector3(b.x, b.y, b.z), q.setFromAxisAngle(up, b.rot ?? 0), new Vector3(b.sx, b.sy, b.sz)); mesh.setMatrixAt(i, m4) })
    mesh.receiveShadow = true; mesh.castShadow = s !== "facade" && s !== "pavers" && s !== "grass" && s !== "concrete"
    scene.add(mesh)
  }
  const effects = createEffects(renderer, scene, camera, 1.4)

  // ---------------------------------------------------------------- the buildings
  let rubble!: PhysicsWorld
  // ?threads=main, auto or a number: where the physics runs (see physics-host.ts).
  const askedThreads = new URLSearchParams(location.search).get("threads")
  let threadSetting: ThreadSetting = askedThreads === "main" ? "main" : Number(askedThreads) > 0 ? Number(askedThreads) : "auto"
  let pieces: Piece[] = []
  let structures: Structure[] = []
  /** One instanced mesh per material; `slots` says which mesh and which instance each piece is drawn by. */
  let meshes: InstancedMesh[] = []
  const slots = new Map<number, { mesh: InstancedMesh; i: number }>()
  /** The next unused instance at the end of each mesh, for pieces that come from a split. */
  const free = new Map<InstancedMesh, number>()
  let detail = 1
  let didFire = false
  let used = 0

  const build = (d: number) => {
    detail = d
    for (const m of meshes) { scene.remove(m); m.dispose(); (m.material as ThreeMaterial).dispose() }
    meshes = []; slots.clear(); drawn.clear()
    structures = layout(d)
    rubble?.dispose()
    rubble = makeWorld(d, threadSetting, structures)
    cables.build(structures)
    free.clear()
    pieces = structures.flatMap((s) => s.pieces)
    const byMat = new Map<Material, Piece[]>()
    for (const p of pieces) { const m = materialOf(p); const l = byMat.get(m); if (l) l.push(p); else byMat.set(m, [p]) }
    const c = new Color()
    for (const [m, list] of byMat) {
      // Room at the end for the pieces that big ones break into (see SPARE), drawn at no size until they are used.
      const room = SPARE[m] ?? 0
      const mesh = new InstancedMesh(cube, PIECE_MATS[m](), list.length + room)
      const rest = new Float32Array((list.length + room) * 3)
      for (let i = list.length; i < list.length + room; i++) mesh.setMatrixAt(i, zero)
      free.set(mesh, list.length)
      list.forEach((p, i) => {
        rest.set([p.x, p.y, p.z], i * 3)
        slots.set(p.id, { mesh, i })
        mesh.setColorAt(i, p.paint !== undefined ? c.setHex(p.paint) : m === "glass" ? (lit(p.id) ? c.setRGB(1, 1, 1).addScalar(0.12 + (((p.id * 40503) >>> 0) % 100) / 100 * 0.2).multiply(warm) : c.setScalar(1)) : c.setScalar(jitter(p.id)))
      })
      mesh.geometry = cube.clone()
      mesh.geometry.setAttribute("aRest", new InstancedBufferAttribute(rest, 3))
      mesh.castShadow = m !== "glass"; mesh.receiveShadow = true; mesh.frustumCulled = false
      scene.add(mesh)
      meshes.push(mesh)
    }
    effects.setReflective([...wet, ...meshes.filter((_, i) => [...byMat.keys()][i] === "glass")])
    didFire = false
  }

  // ---------------------------------------------------------------- charges and what they throw about
  const charges: Charge[] = []
  const crateMat = new MeshStandardMaterial({ color: 0xb8321f, roughness: 0.6 }), fuseMat = new MeshBasicMaterial({ color: 0xffd34d })
  const placeCharge = (at: Vector3) => {
    if (charges.length >= MAX_CHARGES) return
    const m = new Mesh(cube, crateMat)
    m.scale.set(0.5, 0.5, 0.5); m.position.copy(at); m.castShadow = true
    const fuse = new Mesh(cube, fuseMat)
    fuse.scale.set(0.2, 0.5, 0.2); fuse.position.set(0, 0.6, 0)
    m.add(fuse)
    scene.add(m)
    used++
    charges.push({ x: at.x, y: at.y, z: at.z, mesh: m })
  }

  let seed = 777
  const rand = () => { seed = (seed * 1664525 + 1013904223) >>> 0; return seed / 4294967296 }
  // ?debris=heavy (or off, light, normal) starts on that Debris setting, for screenshots at a low load level.
  const askedDebris = new URLSearchParams(location.search).get("debris")
  let debrisSetting: DebrisSetting = askedDebris === "off" || askedDebris === "light" || askedDebris === "normal" || askedDebris === "heavy" ? askedDebris : "auto"
  let cap = 300
  const fx = new Fx(scene, rand, reduced)
  // Lights are made once and kept: adding or removing a light makes three.js rebuild every material, which would make
  // each blast hitch. Three take turns lighting up the flash of each blast; four follow the biggest fires.
  const flashLights = [0, 1, 2].map(() => { const l = new PointLight(0xffa040, 0, 45); scene.add(l); return l })
  const fireLights = [0, 1, 2, 3].map(() => { const l = new PointLight(0xff8a30, 0, 22, 1.6); scene.add(l); return l })
  const bursts: Burst[] = []
  let nextFlash = 0
  const flashColor = new Color(0xffa040)
  const flash = (at: Vector3, color = 0xffa040) => {
    const light = flashLights[nextFlash++ % flashLights.length]
    light.position.copy(at)
    light.color.copy(flashColor.setHex(color))
    bursts.push({ age: 0, light })
  }
  const fires = new Fires(() => rubble, fx, rand, fireLights)
  const cables = new Cables(scene, fx, flash, rand)
  const charcoal = new Color(0x15110e), tint = new Color()
  /** Darkens a burning piece towards charcoal. */
  const char = (id: number, k: number) => {
    const slot = slots.get(id)
    if (!slot) return
    slot.mesh.getColorAt(slot.i, tint)
    tint.lerp(charcoal, Math.min(1, k * 0.04))
    slot.mesh.setColorAt(slot.i, tint)
    if (slot.mesh.instanceColor) slot.mesh.instanceColor.needsUpdate = true
  }

  // ---------------------------------------------------------------- camera and controls
  const view = { yaw: 0.35, pitch: 0.32, dist: 70, target: new Vector3(-4, 6, -10), shake: 0 }
  // First person by default: walk the block with the mouse and keys, cross-hair to place charges. V swaps to the orbit view.
  const walker = { x: 4, z: 30, yaw: 0.2, pitch: 0.16, on: true, vy: 0, y: 0 }
  // ?view=orbit starts in the orbit view (for screenshots of the whole block).
  const params = new URLSearchParams(location.search)
  if (params.get("view") === "orbit") walker.on = false
  /** ?fx=1 turns ambient occlusion and bloom on at any level, to look at them in screenshots. */
  const allFx = params.get("fx") === "1"
  // ?scale=0.5&taa=1 starts at that render scale, with or without frames blended over time (see upscale.ts).
  let renderScale: { scale: number; temporal: boolean } = { scale: Number(params.get("scale")) || 1, temporal: params.get("taa") === "1" }
  let renderPreset: RenderPreset = (Object.keys(RENDER_PRESETS) as RenderPreset[]).find((k) => RENDER_PRESETS[k].scale === renderScale.scale && RENDER_PRESETS[k].temporal === renderScale.temporal) ?? "native"
  // ?at=x,y,z,yaw,pitch stands you somewhere to look at something up close (for screenshots of the surfaces).
  const at = params.get("at")?.split(",").map(Number)
  if (at && at.length === 5 && at.every(Number.isFinite)) { walker.x = at[0]; walker.y = at[1] - 1.7; walker.z = at[2]; walker.yaw = at[3]; walker.pitch = at[4] }
  const keys = new Set<string>()
  let dragged = 0, dragging = false
  canvas.addEventListener("pointerdown", () => { dragging = true; dragged = 0 })
  addEventListener("pointermove", (e) => {
    if (walker.on) { if (document.pointerLockElement === canvas) { walker.yaw -= e.movementX * 0.0022; walker.pitch = Math.min(1.5, Math.max(-1.5, walker.pitch - e.movementY * 0.0022)) } return }
    if (!dragging) return; dragged += Math.abs(e.movementX) + Math.abs(e.movementY); view.yaw -= e.movementX * 0.005; view.pitch = Math.min(1.45, Math.max(0.05, view.pitch + e.movementY * 0.004)) })
  canvas.addEventListener("wheel", (e) => { view.dist = Math.min(160, Math.max(8, view.dist * (1 + Math.sign(e.deltaY) * 0.08))); e.preventDefault() }, { passive: false })
  addEventListener("keydown", (e) => { keys.add(e.key.toLowerCase()) })
  addEventListener("keyup", (e) => keys.delete(e.key.toLowerCase()))

  const ray = new Raycaster()
  canvas.addEventListener("pointerup", (e) => {
    dragging = false
    if (walker.on && document.pointerLockElement !== canvas) { canvas.requestPointerLock?.(); return }
    if (!walker.on && dragged > 6) return
    // A click puts a charge on whatever is under the pointer: a piece of a building, or the ground.
    const r = canvas.getBoundingClientRect()
    ray.setFromCamera(walker.on ? new Vector2(0, 0) : new Vector2(((e.clientX - r.left) / r.width) * 2 - 1, -((e.clientY - r.top) / r.height) * 2 + 1), camera)
    const hit = ray.intersectObjects([...meshes, ground], false)[0]
    if (!hit || hit.distance > 70) return
    const n = hit.face ? hit.face.normal.clone() : new Vector3(0, 1, 0)
    if (hit.object instanceof InstancedMesh && hit.instanceId !== undefined) { const m = new Matrix4(); hit.object.getMatrixAt(hit.instanceId, m); n.transformDirection(m) }
    else n.set(0, 1, 0)
    placeCharge(hit.point.clone().addScaledVector(n, 0.28))
  })

  // ---------------------------------------------------------------- setting them off
  let queue: Charge[] = []
  let clock = 0
  const detonate = () => { if (!queue.length && charges.length) { queue = charges.splice(0, charges.length); clock = 0 } }
  const goOff = (c: Charge) => {
    const at = new Vector3(c.x, c.y, c.z)
    didFire = true
    scene.remove(c.mesh)
    // Charges waiting close to this one are caught in the blast: they jump the line and go off a beat later.
    const near = caught(c, queue)
    if (near.length) { const hit = near.map((i) => queue[i]); queue = [...hit, ...queue.filter((_, i) => !near.includes(i))]; clock = FUSE_GAP - 0.12 }
    rubble.detonate(at, 1)
    flash(at)
    const s = settingsFor(lastLevel)
    fx.sparkBurst(at, 50 + s.passes * 8, 14)
    fx.chunkBurst(at, 24 + s.passes * 4, "concrete", 0.35, 9)
    fx.smokePlume(at, reduced ? 8 : 28)
    fx.dustCloud(at, reduced ? 10 : 34, 2.2, "concrete", 1.6)
    fx.fireball(at, reduced ? 20 : 70)
    fires.ignite(at, 4)
    if (!reduced) view.shake = Math.max(view.shake, 0.55)
  }

  /** What the physics reported since the last frame, shown: dust where masonry breaks, sparks where steel does, and so on. */
  const showEvents = () => {
    let impact = 0, surges = 0
    for (const e of rubble.events) {
      const at = { x: e.x, y: e.y, z: e.z }
      switch (e.kind) {
        case "shatter": fx.shatter(at, Math.min(28, 6 + Math.round(e.size * 6)), e.size * 0.5); break
        case "creak": fx.trickle(at, e.material); break
        case "split": {
          // Draw the new pieces with the old one's colour, in the spare instances at the end of its mesh.
          const from = slots.get(e.parent!)
          if (!from) break
          const colour = new Color()
          from.mesh.getColorAt(from.i, colour)
          from.mesh.setMatrixAt(from.i, zero)
          const rest = from.mesh.geometry.getAttribute("aRest") as InstancedBufferAttribute
          for (const id of e.children ?? []) {
            const p = rubble.pieces.get(id)
            const i = free.get(from.mesh) ?? from.mesh.count
            if (!p || i >= from.mesh.count) continue
            free.set(from.mesh, i + 1)
            slots.set(id, { mesh: from.mesh, i })
            from.mesh.setColorAt(i, colour)
            rest.setXYZ(i, p.x, p.y, p.z)
            pieces.push(p)
          }
          rest.needsUpdate = true
          if (from.mesh.instanceColor) from.mesh.instanceColor.needsUpdate = true
          pieces = pieces.filter((q) => q.id !== e.parent)
          fx.dustCloud(at, 2, 0.8 + e.size * 0.5, e.material, 0.5)
          fx.chunkBurst(at, 3, e.material, 0.2, 3)
          break
        }
        case "break":
          if (e.material === "steel") { fx.sparkBurst(at, 14, 7); fx.dustCloud(at, 1, 0.6, "steel", 0.3) }
          else if (e.material === "wood") { fx.chunkBurst(at, 2, "wood", 0.25, 3); fx.dustCloud(at, 1, 0.7, "wood", 0.3) }
          else if (e.material !== "glass") { fx.dustCloud(at, e.material === "brick" ? 3 : 2, 1.5 + e.size * 1.5, e.material, 0.8); if (rand() < 0.5) fx.chunkBurst(at, 2, e.material, 0.22, 2.5) }
          break
        case "impact":
          impact += e.size
          // Something heavy landing hard sends dust rolling out along the ground.
          if (surges < 3 && e.material !== "steel" && (e.mass ?? 0) > 25 && e.size > 5 && e.y < 3) { surges++; fx.surge(at, reduced ? 6 : 16, e.material, 2 + e.size * 0.5) }
          if (e.material === "steel") { if (e.size > 6) fx.sparkBurst(at, 8, e.size * 0.6) }
          else fx.dustCloud(at, Math.min(6, 1 + Math.round(e.size / 3)), 1.2 + e.size * 0.25, e.material, 1.2)
          if (e.material !== "steel" && e.size > 7 && rand() < 0.6) fx.chunkBurst(at, 3, e.material, 0.25, e.size * 0.4)
          break
      }
    }
    rubble.events.length = 0
    // A floor landing makes the ground shake.
    if (!reduced && impact > 40) view.shake = Math.min(0.9, Math.max(view.shake, impact / 400))
  }

  const q = new Quaternion(), pos = new Vector3(), scl = new Vector3(), m4 = new Matrix4(), zero = new Matrix4().makeScale(0, 0, 0)
  let lastLevel = 1
  const sized = { w: 0, h: 0, pr: 0 }

  /** Pieces already drawn where they are, by the still body (or gone marker) they were drawn for. */
  const drawn = new Map<number, number>()
  const ahead = new Vector3()
  const GONE = -1
  const touched = new Set<InstancedMesh>()
  const syncPieces = () => {
    for (const p of pieces) {
      const slot = slots.get(p.id)
      if (!slot) continue
      // Only pieces that moved are written: a settled block is thousands of pieces that would otherwise be sent to the
      // graphics card again every frame for nothing.
      const still = rubble.pieces.has(p.id) ? rubble.stillKey(p.id) : GONE
      if (still !== 0 && drawn.get(p.id) === still) continue
      if (still === GONE) slot.mesh.setMatrixAt(slot.i, zero)
      else {
        const t = rubble.transform(p.id)
        q.set(t.qx, t.qy, t.qz, t.qw); pos.set(t.x, t.y, t.z); scl.set(p.sx, p.sy, p.sz)
        m4.compose(pos, q, scl)
        slot.mesh.setMatrixAt(slot.i, m4)
      }
      if (still !== 0) drawn.set(p.id, still); else drawn.delete(p.id)
      touched.add(slot.mesh)
    }
    for (const m of touched) m.instanceMatrix.needsUpdate = true
    touched.clear()
  }

  // Frame timing (see FramePerf): sums over the current second, published once a second.
  const perfSum = { physicsMs: 0, drawSyncMs: 0, effectsMs: 0, renderMs: 0 }
  let perfFrames = 0, perfWorst = 0, perfStart = performance.now(), lastFrameAt = 0
  const notePerf = () => {
    const now = performance.now()
    if (lastFrameAt) perfWorst = Math.max(perfWorst, now - lastFrameAt)
    lastFrameAt = now
    perfFrames++
    if (now - perfStart < 1000) return
    const n = Math.max(1, perfFrames), r = (v: number) => Math.round((v / n) * 100) / 100
    const out: FramePerf = { physicsMs: r(perfSum.physicsMs), drawSyncMs: r(perfSum.drawSyncMs), effectsMs: r(perfSum.effectsMs), renderMs: r(perfSum.renderMs), frameMs: Math.round(((now - perfStart) / n) * 100) / 100, worstMs: Math.round(perfWorst * 100) / 100, frames: perfFrames, threads: rubble.threads }
    ;(window as unknown as { __stressPerf: FramePerf }).__stressPerf = out
    perfSum.physicsMs = perfSum.drawSyncMs = perfSum.effectsMs = perfSum.renderMs = 0
    perfFrames = 0; perfWorst = 0; perfStart = now
  }

  build(1)
  syncPieces()
  // Warm-up: draw one frame with every effect any load level can switch on, every particle kind and a charge, so all
  // their shaders are built now rather than as a stutter on the first blast or the first step up in load.
  {
    const proto = new Mesh(cube, crateMat)
    proto.add(new Mesh(cube, fuseMat))
    proto.position.set(0, -50, 0)
    scene.add(proto)
    fx.warmUp(true)
    for (const temporal of [false, true]) {
      effects.setLevel(true, true, true, temporal)
      effects.setRenderScale(temporal ? 0.5 : 1, temporal)
      renderer.compile(scene, camera)
      effects.render()
    }
    effects.setLevel(false, false, false, false)
    effects.setRenderScale(1, false)
    fx.warmUp(false)
    scene.remove(proto)
  }

  return {
    reset(level) {
      for (const c of charges) scene.remove(c.mesh)
      charges.length = 0; queue = []; used = 0; fx.clear(); fires.clear()
      build(detailFor(level))
      syncPieces()
    },
    detonate,
    setRenderPreset(p) { renderPreset = p; renderScale = { scale: RENDER_PRESETS[p].scale, temporal: RENDER_PRESETS[p].temporal } },
    setThreads(t, level) { threadSetting = t; this.reset(level) },
    cycleDebris() { const order: DebrisSetting[] = ["auto", "off", "light", "normal", "heavy"]; debrisSetting = order[(order.indexOf(debrisSetting) + 1) % order.length]; return debrisSetting },
    fired: () => didFire,
    info() {
      const s = rubble.stats()
      return { chargesLeft: MAX_CHARGES - used, maxCharges: MAX_CHARGES, pieces: pieces.length, bodies: s.bodies, joints: s.joints, debris: debrisSetting, debrisCap: cap, detail, threads: rubble.activeThreads, threadsMax: rubble.threads, threadSetting: String(threadSetting), render: renderPreset }
    },
    status() {
      const s = rubble.stats()
      const up = structures.filter((st) => standing(st, (id) => (rubble.pieces.has(id) ? rubble.transform(id).y + (rubble.pieces.get(id)!.sy / 2) : null))).length
      const left = up === 0 ? "everything is down" : `${up} of ${structures.length} structures still standing`
      return `${left} · charges ${MAX_CHARGES - used} of ${MAX_CHARGES} left · ${pieces.length} planks, ${s.bodies} bodies, ${s.joints} joints holding · detail ${detail} · debris ${debrisSetting} (${cap})`
    },
    resize() {
      camera.aspect = innerWidth / Math.max(1, innerHeight); camera.updateProjectionMatrix()
      const pr = renderer.getPixelRatio()
      if (sized.w !== innerWidth || sized.h !== innerHeight || sized.pr !== pr) { sized.w = innerWidth; sized.h = innerHeight; sized.pr = pr; effects.setSize(innerWidth, innerHeight, pr) }
    },
    script(which) {
      // The same thing you would do by clicking: charges at the foot of a building's front columns, then set them all off.
      const near = (site: { x: number; z: number }, test: (p: Piece) => boolean, out: number, n = MAX_CHARGES) => {
        const building = structures.find((st) => Math.hypot(st.pieces[0].x - site.x, st.pieces[0].z - site.z) < 12 && st.label)
        const cols = (building?.pieces ?? []).filter((p) => p.bearing && p.y - p.sy / 2 < 0.05 && test(p)).sort((a, b) => a.x - b.x || a.z - b.z).slice(0, n)
        for (const p of cols) placeCharge(new Vector3(p.x, p.y, p.z + (p.z > site.z ? 1 : -1) * (p.sz / 2 + out)))
      }
      const H = SITES.hotel, G = SITES.glass, P = SITES.garage
      if (which === "hotel") { near(H, (p) => p.z > H.z + 3, 0.3); walker.x = H.x + 14; walker.z = H.z + 30 }
      else if (which === "glass") { near(G, (p) => p.material === "steel" && (p.z > G.z + 4 || p.x > G.x + 4), 0.25); walker.x = G.x - 8; walker.z = G.z + 40 }
      else if (which === "garage") { near(P, (p) => p.z > P.z + 5, 0.3); walker.x = P.x - 14; walker.z = P.z + 26 }
      else if (which === "crane") { const C = SITES.crane; for (const [dx, dz] of [[1.8, -1.8], [1.8, 0], [1.8, 1.8], [0, -1.8], [0, 1.8]]) placeCharge(new Vector3(C.x + dx, 1.4, C.z + dz)); walker.x = C.x - 8; walker.z = C.z + 26 }
      else if (which === "power") {
        // Charges at the foot of the transformer pole and its neighbour: the wires rip, arc and fall.
        for (const k of [0, 1]) { const P = POLES[k]; placeCharge(new Vector3(P.x + 0.5, 0.4, P.z + 0.4)); placeCharge(new Vector3(P.x - 0.5, 0.4, P.z - 0.4)) }
        walker.x = -2; walker.z = 8
      }
      else if (which === "church") {
        // Charges at the foot of the bell tower's front and sides: its back wall still stands against the church, so it
        // tears away and tips into the square. One more in the roof starts a fire.
        const K = SITES.church
        near(K, (p) => p.z < K.z - 10.2, 0.3, 7)
        placeCharge(new Vector3(K.x - 1, 8.4, K.z - 2))
        walker.x = K.x - 14; walker.z = K.z - 32
      }
      else { const T = SITES.tower; for (const [dx, dz] of [[1.7, -1.7], [1.7, 0], [1.7, 1.7], [0.8, -1.7], [0.8, 1.7]]) placeCharge(new Vector3(T.x + dx, 1, T.z + dz)); walker.x = T.x + 12; walker.z = T.z + 16 }
      const target = which === "hotel" ? H : which === "glass" ? G : which === "garage" ? P : which === "crane" ? SITES.crane : which === "church" ? SITES.church : which === "power" ? { x: -4, z: -5.5 } : SITES.tower
      walker.yaw = Math.atan2(-(target.x - walker.x), -(target.z - walker.z))
      walker.pitch = which === "glass" || which === "crane" || which === "church" ? 0.32 : 0.2
      // The orbit view looks at the same building from the same side.
      view.target.set(target.x, which === "glass" || which === "church" ? 12 : 8, target.z - (which === "church" ? 6 : 0))
      view.yaw = Math.atan2(walker.x - target.x, walker.z - target.z); view.pitch = 0.3; view.dist = which === "glass" ? 62 : which === "church" ? 44 : 48
      detonate()
    },
    frame(dt, level) {
      lastLevel = level
      cap = Math.min(2500, debrisCap(debrisSetting, level))
      const s: LoadSettings = settingsFor(level)
      renderer.toneMapping = ACESFilmicToneMapping
      renderer.toneMappingExposure = 1.05
      // Walking.
      if (keys.delete("v")) walker.on = !walker.on, document.exitPointerLock?.()
      if (walker.on) {
        const fwd = (keys.has("w") ? 1 : 0) - (keys.has("s") ? 1 : 0), side = (keys.has("d") ? 1 : 0) - (keys.has("a") ? 1 : 0)
        const sp = (keys.has("shift") ? 11 : 5.5) * dt
        walker.x += (-Math.sin(walker.yaw) * fwd + Math.cos(walker.yaw) * side) * sp
        walker.z += (-Math.cos(walker.yaw) * fwd - Math.sin(walker.yaw) * side) * sp
        walker.x = Math.min(60, Math.max(-60, walker.x)); walker.z = Math.min(60, Math.max(-60, walker.z))
        if (keys.has(" ") && walker.y <= 0.001) walker.vy = 5
        if (!at || walker.y <= 0) { walker.vy -= 14 * dt; walker.y = Math.max(0, walker.y + walker.vy * dt); if (walker.y === 0) walker.vy = 0 }
      }
      // Camera controls.
      const pan = walker.on ? 0 : (keys.has("w") ? 1 : 0) - (keys.has("s") ? 1 : 0), strafe = walker.on ? 0 : (keys.has("d") ? 1 : 0) - (keys.has("a") ? 1 : 0)
      if (pan || strafe) {
        view.target.x += (-Math.sin(view.yaw) * pan + Math.cos(view.yaw) * strafe) * dt * 14
        view.target.z += (-Math.cos(view.yaw) * pan - Math.sin(view.yaw) * strafe) * dt * 14
      }
      if (keys.has("q")) view.yaw += dt * 1.4
      if (keys.has("e")) view.yaw -= dt * 1.4
      if (keys.has("b")) { keys.delete("b"); detonate() }
      if (keys.has("r")) { keys.delete("r"); this.reset(level) }
      if (keys.has("z") || keys.has("backspace")) { keys.delete("z"); keys.delete("backspace"); const c = charges.pop(); if (c) { scene.remove(c.mesh); used-- } }

      // Fuses, physics, and what the physics says happened.
      if (queue.length) { clock += dt; if (clock >= FUSE_GAP) { clock = 0; goOff(queue.shift()!) } }
      let mark = performance.now()
      const lap = () => { const now = performance.now(), d = now - mark; mark = now; return d }
      rubble.step(dt)
      perfSum.physicsMs += lap()
      fx.setCap(cap, innerHeight * renderer.getPixelRatio())
      showEvents()
      syncPieces()
      perfSum.drawSyncMs += lap()

      // Effects.
      for (let i = bursts.length - 1; i >= 0; i--) {
        const b = bursts[i]
        b.age += dt
        b.light.intensity = Math.max(0, 80 * (1 - b.age / 0.5))
        if (b.age >= 0.5) { b.light.intensity = 0; bursts.splice(i, 1) }
      }
      fires.step(dt, char)
      cables.step(dt, rubble)
      fx.step(dt)
      perfSum.effectsMs += lap()
      for (const c of charges) c.mesh.rotation.y += dt

      // Rebuild at a different detail when nothing has been set off yet.
      const want = detailFor(level)
      if (want !== detail && !didFire && !queue.length) { this.reset(level) }

      // Camera.
      view.shake = Math.max(0, view.shake - dt * 1.6)
      const sh = view.shake * view.shake
      if (walker.on) {
        camera.position.set(walker.x + (rand() - 0.5) * sh * 0.4, 1.7 + walker.y + (rand() - 0.5) * sh * 0.4, walker.z)
        camera.rotation.set(walker.pitch, walker.yaw, 0, "YXZ")
      } else {
        camera.position.set(
          view.target.x + Math.sin(view.yaw) * Math.cos(view.pitch) * view.dist + (rand() - 0.5) * sh,
          view.target.y + Math.sin(view.pitch) * view.dist + (rand() - 0.5) * sh,
          view.target.z + Math.cos(view.yaw) * Math.cos(view.pitch) * view.dist + (rand() - 0.5) * sh,
        )
        camera.lookAt(view.target)
      }
      // Shadows cover the ground in front of the camera.
      const look = walker.on ? ahead.set(walker.x - Math.sin(walker.yaw) * 30, 0, walker.z - Math.cos(walker.yaw) * 30) : view.target
      sun.target.position.copy(look)
      sun.position.copy(look).addScaledVector(sunDir, 200)
      skyMesh.position.copy(camera.position); sunDisc.position.copy(camera.position).addScaledVector(sunDir, 560)
      if (sun.shadow.mapSize.x !== s.shadowSize) { sun.shadow.mapSize.set(s.shadowSize, s.shadowSize); sun.shadow.map?.dispose(); sun.shadow.map = null }
      effects.setGrade(true)
      effects.setLevel(s.occlusion || allFx, s.bloom || allFx, s.reflections || allFx, s.sharpReflections)
      effects.setRenderScale(renderScale.scale, renderScale.temporal)
      this.resize()
      for (let i = 0; i < s.passes; i++) effects.render()
      perfSum.renderMs += lap()
      notePerf()
    },
  }
}
