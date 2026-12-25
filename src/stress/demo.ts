// Demolition: a small yard with a tower, a house, a footbridge, a water tank and a crane, all made of planks and beams.
// Place charges on them and set them off. Collapse comes from the physics in rubble.ts, not from a script.
import {
  AmbientLight, BoxGeometry, Color, DirectionalLight, DoubleSide, Fog, HemisphereLight, InstancedMesh, Matrix4, Mesh,
  Float32BufferAttribute, MeshBasicMaterial, MeshLambertMaterial, PCFSoftShadowMap, PerspectiveCamera, PlaneGeometry, PointLight, Quaternion,
  Raycaster, Scene, SphereGeometry, Vector2, Vector3, type WebGLRenderer,
} from "three"
import { debrisCap, settingsFor, type DebrisSetting, type LoadSettings } from "./load"
import { createEffects } from "./post"
import { Rubble } from "./rubble"
import { caught } from "./chain"
import { skyAt } from "./sky"
import { Smoke } from "./smoke"
import { buildBridge, buildCrane, buildCrates, buildFence, buildHouse, buildScaffold, buildTank, buildTower, buildWall, type Piece, type Structure } from "./structure"

export const MAX_CHARGES = 8
/** Seconds between charges going off when you set them all off. */
const FUSE_GAP = 0.45

const COLORS: Record<string, number> = { post: 0xb98a4e, board: 0xd8ad6e, beam: 0x93683c, block: 0x8e9399 }
const jitter = (id: number) => 0.9 + ((id * 2654435761) % 1000) / 1000 * 0.2

/** More, smaller planks as the load level goes up. */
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
}

interface Charge { x: number; y: number; z: number; mesh: Mesh }
interface Burst { mesh: Mesh; age: number; light: PointLight }

export interface Demo {
  frame(dt: number, level: number): void
  /** Starts the yard again. Detail (how many planks each wall is cut into) follows the load level. */
  reset(level: number): void
  detonate(): void
  /** Off, Light, Normal, Heavy or Auto (follows the load level). */
  cycleDebris(): DebrisSetting
  status(): string
  /** The same numbers as status(), for the HUD. */
  info(): DemoInfo
  /** Whether anything has been set off since the last reset. */
  fired(): boolean
  resize(): void
  /** Sets up and sets off charges along one side of the tower's base, for screenshots. */
  script(which: string): void
}

function layout(detail: number): Structure[] {
  return [
    buildTower({ x: -14, z: 0 }, detail),
    buildHouse({ x: 6, z: -9 }, detail),
    buildBridge({ x: 4, z: 12 }, detail),
    buildTank({ x: 20, z: 8 }, detail),
    buildCrane({ x: -4, z: -16 }, detail),
    buildScaffold({ x: -24, z: -10 }, detail),
    buildWall({ x: 24, z: -8 }, detail),
    buildCrates({ x: -2, z: 7 }, detail),
    buildFence({ x: -9, z: 14 }, detail),
    buildFence({ x: 13, z: 1 }, detail, 8100),
  ]
}

export function createDemo(renderer: WebGLRenderer, canvas: HTMLCanvasElement): Demo {
  const scene = new Scene()
  const camera = new PerspectiveCamera(55, 1, 0.3, 400)
  const sky = skyAt(0.4)
  scene.background = new Color(sky.horizon[0], sky.horizon[1], sky.horizon[2])
  scene.fog = new Fog(scene.background as Color, 90, 260)
  scene.add(new HemisphereLight(0xcfe3ff, 0x6b6250, 0.85), new AmbientLight(0xffffff, 0.15))
  const sun = new DirectionalLight(0xfff0d2, 1.9)
  sun.position.set(40, 70, 30)
  sun.castShadow = true
  sun.shadow.camera.left = -45; sun.shadow.camera.right = 45; sun.shadow.camera.top = 45; sun.shadow.camera.bottom = -45
  sun.shadow.camera.near = 10; sun.shadow.camera.far = 200
  sun.shadow.bias = -0.0006
  scene.add(sun, sun.target)
  renderer.shadowMap.type = PCFSoftShadowMap
  // Ground: flat where the buildings are (that is where the physics floor is), rolling hills further out.
  const gg = new PlaneGeometry(300, 300, 150, 150)
  const gp = gg.attributes.position, gc: number[] = []
  const hill = (x: number, y: number) => Math.sin(x * 0.045) * Math.cos(y * 0.05) * 4 + Math.sin(x * 0.11 + y * 0.07) * 1.2
  for (let i = 0; i < gp.count; i++) {
    const x = gp.getX(i), y = gp.getY(i), d = Math.hypot(x, y)
    const k = Math.min(1, Math.max(0, (d - 42) / 40))
    const h = Math.max(0, hill(x, y) + 2) * k * k * (3 - 2 * k) * 1.4
    gp.setZ(i, h)
    const patch = 0.88 + 0.12 * Math.sin(x * 0.7) * Math.cos(y * 0.6)
    const path = Math.abs(x * 0.35 - y * 0.2 + 3) < 1.4 && d < 36 ? 1 : 0
    const c = new Color(path ? 0xb59c73 : h > 3 ? 0x6e8a4c : 0x7a9a5a).multiplyScalar(patch)
    gc.push(c.r, c.g, c.b)
  }
  gg.setAttribute("color", new Float32BufferAttribute(gc, 3))
  gg.computeVertexNormals()
  const ground = new Mesh(gg, new MeshLambertMaterial({ vertexColors: true }))
  ground.rotation.x = -Math.PI / 2
  ground.receiveShadow = true
  scene.add(ground)
  // Scenery that stays put: trees, rocks and lamp posts, in one instanced mesh each.
  let ps = 4242
  const pr = () => { ps = (ps * 1664525 + 1013904223) >>> 0; return ps / 4294967296 }
  const heightAt = (x: number, z: number) => { const d = Math.hypot(x, z), k = Math.min(1, Math.max(0, (d - 42) / 40)); return Math.max(0, hill(x, -z) + 2) * k * k * (3 - 2 * k) * 1.4 }
  const props: { x: number; y: number; z: number; sx: number; sy: number; sz: number; c: number }[] = []
  for (let n = 0; n < 70; n++) {
    const a = pr() * Math.PI * 2, d = 34 + pr() * 55, x = Math.cos(a) * d, z = Math.sin(a) * d, y = heightAt(x, z), h = 3 + pr() * 3
    props.push({ x, y: y + h / 2, z, sx: 0.5, sy: h, sz: 0.5, c: 0x6b4a2b })
    for (const [dy, w] of [[h, 3.2], [h + 1.3, 2.3], [h + 2.4, 1.3]]) props.push({ x, y: y + dy, z, sx: w, sy: 1.4, sz: w, c: n % 3 ? 0x3f7a3a : 0x55872f })
  }
  for (let n = 0; n < 40; n++) {
    const a = pr() * Math.PI * 2, d = 22 + pr() * 40, x = Math.cos(a) * d, z = Math.sin(a) * d, w = 0.5 + pr() * 1.2
    props.push({ x, y: heightAt(x, z) + w * 0.35, z, sx: w * 1.4, sy: w * 0.8, sz: w, c: 0x8a8d90 })
  }
  for (let n = 0; n < 12; n++) {
    const x = -34 + n * 6.2, z = 30 + Math.sin(n) * 1.5
    props.push({ x, y: 2, z, sx: 0.15, sy: 4, sz: 0.15, c: 0x44484c }, { x, y: 4.1, z, sx: 0.7, sy: 0.25, sz: 0.7, c: 0xfff0b0 })
  }
  const propMesh = new InstancedMesh(new BoxGeometry(1, 1, 1), new MeshLambertMaterial({ color: 0xffffff }), props.length)
  props.forEach((p, i) => { propMesh.setMatrixAt(i, new Matrix4().compose(new Vector3(p.x, p.y, p.z), new Quaternion().setFromAxisAngle(new Vector3(0, 1, 0), i), new Vector3(p.sx, p.sy, p.sz))); propMesh.setColorAt(i, new Color(p.c)) })
  propMesh.castShadow = true; propMesh.receiveShadow = true; propMesh.frustumCulled = false
  scene.add(propMesh)
  const effects = createEffects(renderer, scene, camera)

  const cube = new BoxGeometry(1, 1, 1)
  let rubble!: Rubble
  let pieces: Piece[] = []
  let mesh!: InstancedMesh
  let detail = 1
  let didFire = false
  let used = 0

  const build = (d: number) => {
    detail = d
    if (mesh) { scene.remove(mesh); mesh.dispose() }
    const structures = layout(d)
    rubble = new Rubble(structures)
    pieces = structures.flatMap((s) => s.pieces)
    mesh = new InstancedMesh(cube, new MeshLambertMaterial({ color: 0xffffff }), pieces.length)
    mesh.castShadow = true; mesh.receiveShadow = true; mesh.frustumCulled = false
    const c = new Color()
    pieces.forEach((p, i) => {
      const water = p.kind === "block" && p.mass / (p.sx * p.sy * p.sz) < 1.5
      mesh.setColorAt(i, c.setHex(water ? 0x6f93a8 : COLORS[p.kind]).multiplyScalar(jitter(p.id)))
    })
    scene.add(mesh)
    didFire = false
  }

  // Charges: red crates with a fuse.
  const charges: Charge[] = []
  const crateMat = new MeshLambertMaterial({ color: 0xc0392b }), fuseMat = new MeshBasicMaterial({ color: 0xffd34d })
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

  // Sparks and splinters: a pool of small cubes thrown out by each blast.
  const POOL = 2500
  let seed = 777
  const rand = () => { seed = (seed * 1664525 + 1013904223) >>> 0; return seed / 4294967296 }
  let debrisSetting: DebrisSetting = "auto"
  let cap = 300
  const bits = new InstancedMesh(cube, new MeshLambertMaterial({ color: 0xffffff }), POOL)
  bits.frustumCulled = false
  bits.count = 0
  scene.add(bits)
  const bit = { p: new Float32Array(POOL * 3), v: new Float32Array(POOL * 3), life: new Float32Array(POOL), size: new Float32Array(POOL), n: 0 }
  const bitColor = new Color()
  let ring = 0
  const spawnBits = (at: { x: number; y: number; z: number }, count: number) => {
    for (let k = 0; k < count && cap > 0; k++) {
      // At the cap, the oldest splinter is reused.
      const i = bit.n < cap ? bit.n++ : (ring = (ring + 1) % cap)
      const a = rand() * Math.PI * 2, up = rand() * 0.9 + 0.1, sp = 4 + rand() * 10
      bit.p.set([at.x, at.y, at.z], i * 3)
      bit.v.set([Math.cos(a) * sp * (1 - up * 0.4), up * sp, Math.sin(a) * sp * (1 - up * 0.4)], i * 3)
      bit.life[i] = 0.7 + rand() * 0.9
      bit.size[i] = 0.1 + rand() * 0.22
      bits.setColorAt(i, bitColor.setHex([0xffb347, 0xf2e2b8, 0x8a8f94, 0xd8ad6e][k % 4]))
    }
  }

  // Smoke: grey puffs that rise from every blast. Same on/off and cap as the splinters, and fewer with reduced motion.
  const SMOKE_POOL = 400
  const smoke = new Smoke(SMOKE_POOL, rand)
  const smokeMesh = new InstancedMesh(cube, new MeshLambertMaterial({ color: 0x6d6d70, transparent: true, opacity: 0.55, depthWrite: false }), SMOKE_POOL)
  smokeMesh.frustumCulled = false
  smokeMesh.count = 0
  scene.add(smokeMesh)
  // Flames: small bright puffs that burn at the foot of each blast for a couple of seconds, then die back into the smoke.
  const FIRE_POOL = 120
  const fire = new Smoke(FIRE_POOL, rand)
  const fireMesh = new InstancedMesh(cube, new MeshBasicMaterial({ color: 0xff8a2a, transparent: true, opacity: 0.8, depthWrite: false }), FIRE_POOL)
  fireMesh.frustumCulled = false
  fireMesh.count = 0
  scene.add(fireMesh)

  const bursts: Burst[] = []
  const flashMat = new MeshBasicMaterial({ color: 0xffa640, transparent: true, opacity: 0.9, side: DoubleSide, depthWrite: false })
  const flash = (at: Vector3) => {
    const m = new Mesh(new SphereGeometry(1, 16, 12), flashMat.clone())
    m.position.copy(at)
    const light = new PointLight(0xffa040, 40, 30)
    light.position.copy(at)
    scene.add(m, light)
    bursts.push({ mesh: m, age: 0, light })
  }

  // Camera: orbit round a point on the ground.
  const view = { yaw: 0.9, pitch: 0.42, dist: 46, target: new Vector3(-2, 3, -2), shake: 0 }
  // First person by default: walk the yard with the mouse and keys, cross-hair to place charges. V swaps to the orbit view.
  const walker = { x: 8, z: 22, yaw: 0.3, pitch: -0.1, on: true, vy: 0, y: 0 }
  const reduced = matchMedia("(prefers-reduced-motion: reduce)").matches
  const keys = new Set<string>()
  let dragged = 0, dragging = false
  canvas.addEventListener("pointerdown", () => { dragging = true; dragged = 0 })
  addEventListener("pointermove", (e) => {
    if (walker.on) { if (document.pointerLockElement === canvas) { walker.yaw -= e.movementX * 0.0022; walker.pitch = Math.min(1.5, Math.max(-1.5, walker.pitch - e.movementY * 0.0022)) } return }
    if (!dragging) return; dragged += Math.abs(e.movementX) + Math.abs(e.movementY); view.yaw -= e.movementX * 0.005; view.pitch = Math.min(1.45, Math.max(0.05, view.pitch + e.movementY * 0.004)) })
  canvas.addEventListener("wheel", (e) => { view.dist = Math.min(110, Math.max(8, view.dist * (1 + Math.sign(e.deltaY) * 0.08))); e.preventDefault() }, { passive: false })
  addEventListener("keydown", (e) => { keys.add(e.key.toLowerCase()) })
  addEventListener("keyup", (e) => keys.delete(e.key.toLowerCase()))

  const ray = new Raycaster()
  canvas.addEventListener("pointerup", (e) => {
    dragging = false
    if (walker.on && document.pointerLockElement !== canvas) { canvas.requestPointerLock?.(); return }
    if (!walker.on && dragged > 6) return
    if (paused) return
    // A click puts a charge on whatever is under the pointer: a plank, or the ground.
    const r = canvas.getBoundingClientRect()
    ray.setFromCamera(walker.on ? new Vector2(0, 0) : new Vector2(((e.clientX - r.left) / r.width) * 2 - 1, -((e.clientY - r.top) / r.height) * 2 + 1), camera)
    const hit = ray.intersectObjects([mesh, ground], false)[0]
    if (!hit || hit.distance > 60) return
    const n = hit.face ? hit.face.normal.clone() : new Vector3(0, 1, 0)
    if (hit.object === mesh && hit.instanceId !== undefined) { const m = new Matrix4(); mesh.getMatrixAt(hit.instanceId, m); n.transformDirection(m) }
    else n.set(0, 1, 0)
    placeCharge(hit.point.clone().addScaledVector(n, 0.28))
  })
  let paused = false

  // Setting them off, one after another.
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
    spawnBits(at, Math.min(cap, 60 + settingsFor(lastLevel).passes * 12) )
    if (cap > 0) { smoke.spawn(at, reduced ? 8 : 24, 1.4); fire.spawn({ x: at.x, y: at.y - 0.2, z: at.z }, reduced ? 4 : 14, 1.0, 0.45) }
    if (!reduced) view.shake = 0.5
  }

  const q = new Quaternion(), pos = new Vector3(), scl = new Vector3(), m4 = new Matrix4()
  let lastLevel = 1
  const sized = { w: 0, h: 0, pr: 0 }
  let acc = 0

  const syncPieces = () => {
    pieces.forEach((p, i) => {
      if (!rubble.pieces.has(p.id)) { m4.makeScale(0, 0, 0); mesh.setMatrixAt(i, m4); return }
      const t = rubble.transform(p.id)
      q.set(t.qx, t.qy, t.qz, t.qw); pos.set(t.x, t.y, t.z); scl.set(p.sx, p.sy, p.sz)
      m4.compose(pos, q, scl)
      mesh.setMatrixAt(i, m4)
    })
    mesh.instanceMatrix.needsUpdate = true
  }

  build(1)
  syncPieces()

  return {
    reset(level) {
      for (const c of charges) scene.remove(c.mesh)
      charges.length = 0; queue = []; used = 0; smoke.n = 0; fire.n = 0
      build(detailFor(level))
      syncPieces()
    },
    detonate,
    cycleDebris() { const order: DebrisSetting[] = ["auto", "off", "light", "normal", "heavy"]; debrisSetting = order[(order.indexOf(debrisSetting) + 1) % order.length]; return debrisSetting },
    fired: () => didFire,
    info() {
      const s = rubble.stats()
      return { chargesLeft: MAX_CHARGES - used, maxCharges: MAX_CHARGES, pieces: pieces.length, bodies: s.bodies, joints: s.joints, debris: debrisSetting, debrisCap: cap, detail }
    },
    status() {
      const s = rubble.stats()
      return `charges ${MAX_CHARGES - used} of ${MAX_CHARGES} left · ${pieces.length} planks, ${s.bodies} bodies, ${s.joints} joints holding · detail ${detail} · debris ${debrisSetting} (${cap})`
    },
    resize() {
      camera.aspect = innerWidth / Math.max(1, innerHeight); camera.updateProjectionMatrix()
      const pr = renderer.getPixelRatio()
      if (sized.w !== innerWidth || sized.h !== innerHeight || sized.pr !== pr) { sized.w = innerWidth; sized.h = innerHeight; sized.pr = pr; effects.setSize(innerWidth, innerHeight, pr) }
    },
    script(which) {
      // The same thing you would do by clicking: charges along one side of a base.
      const spots = which === "crane"
        ? [[-2.2, 0.45, -17.8], [-2.2, 0.45, -16], [-2.2, 0.45, -14.2], [-4, 0.45, -17.8], [-4, 0.45, -14.2]]
        : [[-12.3, 1, -1.7], [-12.3, 1, 0], [-12.3, 1, 1.7], [-13.2, 1, -1.7], [-13.2, 1, 1.7]]
      for (const [x, y, z] of spots) placeCharge(new Vector3(x, y, z))
      const look = which === "crane" ? { x: -4, z: -16, fx: 4, fz: -3, py: 5 } : { x: -14, z: 0, fx: 14, fz: 10, py: 5 }
      walker.x = look.x + look.fx + (which === "crane" ? 8 : 6); walker.z = look.z + look.fz + (which === "crane" ? 12 : 14)
      walker.yaw = Math.atan2(-(look.x - walker.x), -(look.z - walker.z)); walker.pitch = 0.12
      if (which === "crane") { walker.x = -9; walker.z = -2; walker.yaw = Math.atan2(-(-4 - walker.x), -(-16 - walker.z)); walker.pitch = 0.3 }
      if (which === "tower") { walker.x = -2; walker.z = 16; walker.yaw = Math.atan2(-(-14 - walker.x), -(0 - walker.z)); walker.pitch = 0.2 }
      detonate()
    },    frame(dt, level) {
      lastLevel = level
      cap = Math.min(POOL, debrisCap(debrisSetting, level))
      if (bit.n > cap) bit.n = cap
      const s: LoadSettings = settingsFor(level)
      // Walking.
      if (keys.delete("v")) walker.on = !walker.on, document.exitPointerLock?.()
      if (walker.on) {
        const fwd = (keys.has("w") ? 1 : 0) - (keys.has("s") ? 1 : 0), side = (keys.has("d") ? 1 : 0) - (keys.has("a") ? 1 : 0)
        const sp = (keys.has("shift") ? 11 : 5.5) * dt
        walker.x += (-Math.sin(walker.yaw) * fwd + Math.cos(walker.yaw) * side) * sp
        walker.z += (-Math.cos(walker.yaw) * fwd - Math.sin(walker.yaw) * side) * sp
        walker.x = Math.min(60, Math.max(-60, walker.x)); walker.z = Math.min(60, Math.max(-60, walker.z))
        if (keys.has(" ") && walker.y <= 0.001) walker.vy = 5
        walker.vy -= 14 * dt; walker.y = Math.max(0, walker.y + walker.vy * dt); if (walker.y === 0) walker.vy = 0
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

      // Fuses.
      if (queue.length) { clock += dt; if (clock >= FUSE_GAP) { clock = 0; goOff(queue.shift()!) } }
      acc += dt
      rubble.step(dt)
      syncPieces()

      // Effects.
      for (let i = bursts.length - 1; i >= 0; i--) {
        const b = bursts[i]
        b.age += dt
        const k = b.age / 0.55
        b.mesh.scale.setScalar(1 + k * 3.2)
        ;(b.mesh.material as MeshBasicMaterial).opacity = Math.max(0, 0.9 * (1 - k))
        b.light.intensity = Math.max(0, 40 * (1 - k * 1.4))
        if (k >= 1) { scene.remove(b.mesh, b.light); (b.mesh.material as MeshBasicMaterial).dispose(); b.mesh.geometry.dispose(); b.light.dispose(); bursts.splice(i, 1) }
      }
      for (let i = 0; i < bit.n; i++) {
        bit.life[i] -= dt
        if (bit.life[i] <= 0) {
          const last = --bit.n
          if (i !== last) { bit.p.copyWithin(i * 3, last * 3, last * 3 + 3); bit.v.copyWithin(i * 3, last * 3, last * 3 + 3); bit.life[i] = bit.life[last]; bit.size[i] = bit.size[last]; bits.setColorAt(i, bitColor.fromArray(bits.instanceColor!.array as unknown as number[], last * 3)) }
          i--; continue
        }
        bit.v[i * 3 + 1] -= 9.8 * dt
        for (let k = 0; k < 3; k++) bit.p[i * 3 + k] += bit.v[i * 3 + k] * dt
        if (bit.p[i * 3 + 1] < 0.05) { bit.p[i * 3 + 1] = 0.05; bit.v[i * 3 + 1] *= -0.3; bit.v[i * 3] *= 0.7; bit.v[i * 3 + 2] *= 0.7 }
        const sz = bit.size[i] * Math.min(1, bit.life[i] * 2)
        m4.makeScale(sz, sz, sz).setPosition(bit.p[i * 3], bit.p[i * 3 + 1], bit.p[i * 3 + 2])
        bits.setMatrixAt(i, m4)
      }
      const smokeCap = Math.min(SMOKE_POOL, Math.round(cap * 0.6))
      if (smokeCap === 0) smoke.n = 0
      smoke.step(dt)
      if (smoke.n > smokeCap) smoke.n = smokeCap
      for (let i = 0; i < smoke.n; i++) {
        const sz = smoke.sizeOf(i)
        m4.makeScale(sz, sz, sz).setPosition(smoke.p[i * 3], smoke.p[i * 3 + 1], smoke.p[i * 3 + 2])
        smokeMesh.setMatrixAt(i, m4)
      }
      if (smokeCap === 0) fire.n = 0
      fire.step(dt)
      for (let i = 0; i < fire.n; i++) {
        const sz = fire.sizeOf(i) * 0.7
        m4.makeScale(sz, sz, sz).setPosition(fire.p[i * 3], fire.p[i * 3 + 1], fire.p[i * 3 + 2])
        fireMesh.setMatrixAt(i, m4)
      }
      fireMesh.count = fire.n
      fireMesh.instanceMatrix.needsUpdate = true
      smokeMesh.count = smoke.n
      smokeMesh.instanceMatrix.needsUpdate = true
      bits.count = bit.n
      bits.instanceMatrix.needsUpdate = true
      if (bits.instanceColor) bits.instanceColor.needsUpdate = true
      for (const c of charges) c.mesh.rotation.y += dt

      // Rebuild at a different detail when nothing has been set off yet.
      const want = detailFor(level)
      if (want !== detail && !didFire && !queue.length) { this.reset(level) }

      // Camera.
      view.shake = Math.max(0, view.shake - dt * 1.6)
      const sh = view.shake * view.shake
      if (walker.on) {
        camera.position.set(walker.x, 1.7 + walker.y, walker.z)
        camera.rotation.set(walker.pitch, walker.yaw, 0, "YXZ")
      } else {
      camera.position.set(
        view.target.x + Math.sin(view.yaw) * Math.cos(view.pitch) * view.dist + (rand() - 0.5) * sh,
        view.target.y + Math.sin(view.pitch) * view.dist + (rand() - 0.5) * sh,
        view.target.z + Math.cos(view.yaw) * Math.cos(view.pitch) * view.dist + (rand() - 0.5) * sh,
      )
      camera.lookAt(view.target)
      }
      sun.target.position.copy(view.target)
      sun.position.copy(view.target).add(new Vector3(40, 70, 30))
      if (sun.shadow.mapSize.x !== s.shadowSize) { sun.shadow.mapSize.set(s.shadowSize, s.shadowSize); sun.shadow.map?.dispose(); sun.shadow.map = null }
      effects.setLevel(s.occlusion, s.bloom)
      this.resize()
      for (let i = 0; i < s.passes; i++) effects.render()
    },
  }
}
