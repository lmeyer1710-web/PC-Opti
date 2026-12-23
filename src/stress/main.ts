// Block City: a tiny third-person voxel city that doubles as Lathe's graphics stress test. You can walk about, get into
// cars and drive, while the load level keeps the graphics card busy. Nothing here touches the network or the disk.
import {
  AmbientLight, BoxGeometry, Color, DirectionalLight, Fog, Group, InstancedMesh, Matrix4, Mesh, MeshLambertMaterial,
  PCFSoftShadowMap, PerspectiveCamera, Scene, WebGLRenderer,
} from "three"
import { generateCity, KIND, SIZE, TINTS } from "./city"
import { LoadController, MAX_LEVEL, settingsFor } from "./load"
import { World } from "./player"
import { stressStore } from "./state"
import { Pedestrians } from "./peds"
import { Traffic } from "./traffic"

const $ = (id: string) => document.getElementById(id) as HTMLElement
const canvas = $("c") as HTMLCanvasElement

function fail(msg: string) {
  $("loading").style.display = "none"
  const e = $("err"); e.style.display = "flex"; e.textContent = msg
  $("hud").style.display = "none"; $("bar").style.display = "none"
}

let renderer: WebGLRenderer
try {
  renderer = new WebGLRenderer({ canvas, antialias: false, powerPreference: "high-performance" })
} catch {
  fail("This PC can't run WebGL, so the 3D test can't start.")
  throw new Error("no webgl")
}

const params = new URLSearchParams(location.search)
const city = generateCity(Number(params.get("seed")) || 42)
const traffic = new Traffic(city, 48, 1)
const world = new World(city, traffic)
const peds = new Pedestrians(city, 60, 1)
const load = new LoadController(Number(params.get("level")) || 5)

// A sidewalk or road cell near the middle to start on.
{
  const mid = Math.floor(SIZE / 2)
  outer: for (let r = 0; r < mid; r++) for (let dy = -r; dy <= r; dy++) for (let dx = -r; dx <= r; dx++) {
    if (city.at(mid + dx, mid + dy) === KIND.sidewalk) { world.player.x = mid + dx + 0.5; world.player.y = mid + dy + 0.5; break outer }
  }
}

const scene = new Scene()
scene.background = new Color(0x9ec9e8)
scene.fog = new Fog(0x9ec9e8, 70, 190)
scene.add(new AmbientLight(0xffffff, 0.75))
const sun = new DirectionalLight(0xfff2d6, 1.6)
sun.castShadow = true
sun.shadow.camera.left = -45; sun.shadow.camera.right = 45; sun.shadow.camera.top = 45; sun.shadow.camera.bottom = -45
sun.shadow.camera.near = 1; sun.shadow.camera.far = 160
sun.shadow.bias = -0.0008
scene.add(sun, sun.target)
renderer.shadowMap.enabled = true
renderer.shadowMap.type = PCFSoftShadowMap
const camera = new PerspectiveCamera(60, 1, 0.5, 260)

const cube = new BoxGeometry(1, 1, 1)
const lit = new MeshLambertMaterial({ color: 0xffffff })
const m4 = new Matrix4()

function instanced(count: number, cast: boolean, receive: boolean) {
  const mesh = new InstancedMesh(cube, lit, Math.max(1, count))
  mesh.castShadow = cast; mesh.receiveShadow = receive; mesh.frustumCulled = false
  scene.add(mesh)
  return mesh
}

// Ground: one flat cube per cell, coloured by what it is. Dashes down the middle of the roads mark the two ways.
{
  const colors: Record<number, number> = { [KIND.road]: 0x3b4048, [KIND.sidewalk]: 0xb4b7bb, [KIND.building]: 0x8c8f94, [KIND.park]: 0x5aa05a }
  const ground = instanced(SIZE * SIZE, false, true)
  let n = 0
  const c = new Color()
  for (let y = 0; y < SIZE; y++) for (let x = 0; x < SIZE; x++) {
    m4.makeScale(1, 0.4, 1).setPosition(x + 0.5, -0.2, y + 0.5)
    ground.setMatrixAt(n, m4)
    ground.setColorAt(n++, c.setHex(colors[city.at(x, y)]).offsetHSL(0, 0, ((x * 7 + y * 13) % 5) * 0.004))
  }
}
{
  const dashes: [number, number, boolean][] = []
  for (let y = 0; y < SIZE; y++) for (let x = 0; x < SIZE; x++) {
    if (city.at(x, y) !== KIND.road) continue
    const inV = x % 16 === 2 && x < SIZE - 3 && y % 4 < 2 && (y % 16 >= 4 || y >= 96), inH = y % 16 === 2 && y < SIZE - 3 && x % 4 < 2 && (x % 16 >= 4 || x >= 96)
    if (inV) dashes.push([x, y, true]); else if (inH) dashes.push([x, y, false])
  }
  const marks = instanced(dashes.length, false, true)
  dashes.forEach(([x, y, v], i) => { m4.makeScale(v ? 0.12 : 1, 0.05, v ? 1 : 0.12).setPosition(x + 0.5, 0.02, y + 0.5); marks.setMatrixAt(i, m4); marks.setColorAt(i, new Color(0xe8d36a)) })
}

// Buildings: columns of cubes. A cube hidden inside the block (surrounded on every side) is left out.
{
  const palette = [0xc96f5a, 0xd9b36a, 0x6f8fb5, 0x8d7bb0, 0x7fae8a, 0xb8b2a4].slice(0, TINTS)
  const h = (x: number, y: number) => (x < 0 || y < 0 || x >= SIZE || y >= SIZE ? 0 : city.height[y * SIZE + x])
  let count = 0
  for (let y = 0; y < SIZE; y++) for (let x = 0; x < SIZE; x++) {
    const t = h(x, y)
    for (let l = 0; l < t; l++) if (l === t - 1 || h(x - 1, y) <= l || h(x + 1, y) <= l || h(x, y - 1) <= l || h(x, y + 1) <= l) count++
  }
  const mesh = instanced(count, true, true)
  let n = 0
  const c = new Color()
  for (let y = 0; y < SIZE; y++) for (let x = 0; x < SIZE; x++) {
    const t = h(x, y)
    for (let l = 0; l < t; l++) {
      if (!(l === t - 1 || h(x - 1, y) <= l || h(x + 1, y) <= l || h(x, y - 1) <= l || h(x, y + 1) <= l)) continue
      m4.makeTranslation(x + 0.5, l + 0.5, y + 0.5)
      mesh.setMatrixAt(n, m4)
      // Every other floor has a band of windows; the roof is darker.
      const base = c.setHex(palette[city.tint[y * SIZE + x]])
      if (l === t - 1) base.multiplyScalar(0.7)
      else if (l % 2 === 1 && (x + y) % 3 !== 0) base.lerp(new Color(0x2a3b52), 0.55)
      mesh.setColorAt(n++, base)
    }
  }
}
{
  const trunks = instanced(city.trees.length * 2, true, true)
  const leaves = instanced(city.trees.length * 3, true, true)
  city.trees.forEach((t, i) => {
    m4.makeScale(0.4, 2, 0.4).setPosition(t.x + 0.5, 1, t.y + 0.5); trunks.setMatrixAt(i, m4); trunks.setColorAt(i, new Color(0x7a5230))
    m4.makeScale(2, 2, 2).setPosition(t.x + 0.5, 3, t.y + 0.5); leaves.setMatrixAt(i, m4); leaves.setColorAt(i, new Color(0x3f8a3f))
  })
  trunks.count = city.trees.length; leaves.count = city.trees.length
}

function voxelCar(color: number) {
  const g = new Group()
  const part = (w: number, h: number, d: number, x: number, y: number, z: number, col: number) => {
    const m = new Mesh(cube, new MeshLambertMaterial({ color: col }))
    m.scale.set(w, h, d); m.position.set(x, y, z); m.castShadow = true; g.add(m)
  }
  part(2.2, 0.7, 1.1, 0, 0.55, 0, color)
  part(1.1, 0.55, 0.95, -0.15, 1.17, 0, 0xcfe6f2)
  for (const sx of [-0.7, 0.7]) for (const sz of [-0.5, 0.5]) part(0.5, 0.5, 0.2, sx, 0.25, sz * 1.1, 0x15171a)
  return g
}

const JACKETS = [0xf2c94c, 0x6b7280, 0x4a5568, 0x7fae8a, 0xb06a6a, 0x6f8fb5]
function voxelPerson(jacket = 0xf2c94c) {
  const g = new Group()
  const part = (w: number, h: number, d: number, x: number, y: number, col: number) => {
    const m = new Mesh(cube, new MeshLambertMaterial({ color: col }))
    m.scale.set(w, h, d); m.position.set(x, y, 0); m.castShadow = true; g.add(m)
  }
  part(0.5, 0.8, 0.35, 0, 0.4, 0x2d4a7a)
  part(0.6, 0.8, 0.4, 0, 1.2, jacket)
  part(0.45, 0.45, 0.45, 0, 1.85, 0xe6b894)
  return g
}

const carViews = new Map<number, Group>()
const parkedViews: Group[] = []
const driven = new Group()
let drivenColor = -1
const person = voxelPerson()
scene.add(person, driven)
const pedViews = peds.people.map((p) => { const v = voxelPerson(JACKETS[(p.tone + 1) % JACKETS.length]); scene.add(v); return v })

function place(g: Group, x: number, y: number, angle: number) {
  g.position.set(x, 0, y)
  // Cars are modelled pointing along +x; the world's y runs towards the camera's +z.
  g.rotation.y = -angle
}

let yaw = Math.PI / 2 + 0.4
let pitchHeight = 11
const keys = new Set<string>()
addEventListener("keydown", (e) => {
  if (e.repeat) return
  const k = e.key.toLowerCase()
  keys.add(k)
  if (k === "f") world.toggleCar()
  else if (k === "[") setLevel(load.level - 1)
  else if (k === "]") setLevel(load.level + 1)
  else if (k === "m") setAuto(!load.auto)
})
addEventListener("keyup", (e) => keys.delete(e.key.toLowerCase()))
let drag = false
canvas.addEventListener("pointerdown", () => { drag = true })
addEventListener("pointerup", () => { drag = false })
addEventListener("pointermove", (e) => { if (drag) { yaw += e.movementX * 0.006; pitchHeight = Math.min(16, Math.max(3, pitchHeight + e.movementY * 0.05)) } })

function setLevel(l: number) { load.set(l); applySettings() }
function setAuto(a: boolean) { load.auto = a; $("auto").setAttribute("aria-pressed", String(a)) }
stressStore.controls = { setLevel, setAuto }
$("down").addEventListener("click", () => { setAuto(false); setLevel(load.level - 1) })
$("up").addEventListener("click", () => { setAuto(false); setLevel(load.level + 1) })
$("auto").addEventListener("click", () => setAuto(!load.auto))

let applied = -1
function applySettings() {
  const s = settingsFor(load.level)
  renderer.setPixelRatio(s.pixelRatio)
  renderer.setSize(innerWidth, innerHeight, false)
  if (sun.shadow.mapSize.x !== s.shadowSize) { sun.shadow.mapSize.set(s.shadowSize, s.shadowSize); sun.shadow.map?.dispose(); sun.shadow.map = null }
  applied = load.level
}
addEventListener("resize", () => { applied = -1 })

// Temperatures come from the same sensor reader the main window uses. In a browser there is none, so they stay empty.
const temps: { cpu: number | null; gpu: number | null } = { cpu: null, gpu: null }
if ((window as unknown as { __TAURI_INTERNALS__?: unknown }).__TAURI_INTERNALS__) {
  const poll = async () => {
    try {
      const { invoke } = await import("@tauri-apps/api/core")
      const t = await invoke<{ cpuTemp: number | null; gpuTemp: number | null } | null>("get_telemetry")
      temps.cpu = t?.cpuTemp ?? null; temps.gpu = t?.gpuTemp ?? null
    } catch { temps.cpu = null; temps.gpu = null }
  }
  void poll()
  setInterval(poll, 2000)
}

const tempText = () => {
  if (!(window as unknown as { __TAURI_INTERNALS__?: unknown }).__TAURI_INTERNALS__) return ""
  const f = (v: number | null) => (v === null ? "not available" : `${Math.round(v)} °C`)
  return ` · CPU ${f(temps.cpu)} · GPU ${f(temps.gpu)}`
}
const stats = $("stats")
let last = performance.now(), shown = 0

let shownOnce = false
function frame(now: number) {
  const ms = now - last; last = now
  if (!shownOnce) { shownOnce = true; requestAnimationFrame(() => { $("loading").style.display = "none" }) }
  const dt = Math.min(0.05, ms / 1000)
  if (ms > 0 && ms < 1000) load.record(ms)
  if (applied !== load.level || canvas.width === 0) applySettings()

  // Controls. On foot, the keys are relative to where the camera looks; in a car they are throttle and steering.
  const fwd = (keys.has("w") || keys.has("arrowup") ? 1 : 0) - (keys.has("s") || keys.has("arrowdown") ? 1 : 0)
  const side = (keys.has("d") || keys.has("arrowright") ? 1 : 0) - (keys.has("a") || keys.has("arrowleft") ? 1 : 0)
  if (keys.has("q")) yaw -= dt * 1.8
  if (keys.has("e")) yaw += dt * 1.8
  if (world.mode === "walk") {
    // The camera sits at +yaw behind the player, looking the other way.
    const lx = -Math.cos(yaw), ly = -Math.sin(yaw)
    world.walk(dt, lx * fwd - ly * side, ly * fwd + lx * side)
  } else world.drive(dt, fwd, side)
  traffic.step(dt, world.blockers())
  peds.step(dt)
  peds.people.forEach((p, i) => place(pedViews[i], p.x, p.y, p.angle))

  // Views follow the simulation.
  for (const c of traffic.cars) {
    let v = carViews.get(c.id)
    if (!v) { v = voxelCar(c.color); scene.add(v); carViews.set(c.id, v) }
    place(v, c.x, c.y, (c.dir * Math.PI) / 2)
  }
  for (const [id, v] of carViews) if (!traffic.cars.some((c) => c.id === id)) { scene.remove(v); carViews.delete(id) }
  while (parkedViews.length < world.parked.length) { const v = voxelCar(world.parked[parkedViews.length].color); scene.add(v); parkedViews.push(v) }
  while (parkedViews.length > world.parked.length) scene.remove(parkedViews.pop()!)
  world.parked.forEach((p, i) => place(parkedViews[i], p.x, p.y, p.angle))
  driven.visible = !!world.car
  if (world.car) {
    if (drivenColor !== world.car.color) { driven.clear(); const v = voxelCar(world.car.color); driven.add(...v.children); drivenColor = world.car.color }
    place(driven, world.car.x, world.car.y, world.car.angle)
  } else drivenColor = -1
  person.visible = world.mode === "walk"
  place(person, world.player.x, world.player.y, world.player.angle)

  // The camera trails the player, and in a car follows the way it is facing.
  if (world.car) yaw += (Math.atan2(Math.sin(world.car.angle + Math.PI - yaw), Math.cos(world.car.angle + Math.PI - yaw))) * Math.min(1, dt * 1.5)
  const dist = world.car ? 14 : 10
  const px = world.player.x, py = world.player.y
  camera.position.set(px + Math.cos(yaw) * dist, pitchHeight + (world.car ? 2 : 0), py + Math.sin(yaw) * dist)
  camera.lookAt(px, 1.2, py)
  camera.aspect = innerWidth / Math.max(1, innerHeight); camera.updateProjectionMatrix()
  sun.position.set(px + 40, 70, py + 25); sun.target.position.set(px, 0, py)

  const s = settingsFor(load.level)
  for (let i = 0; i < s.passes; i++) renderer.render(scene, camera)

  if (load.frameMs) shown = load.frameMs
  if (shown) stats.textContent = `${Math.round(1000 / shown)} fps · ${shown.toFixed(0)} ms · load level ${load.level} of ${MAX_LEVEL}${load.auto ? " (auto)" : ""} · ${world.mode === "drive" ? "driving" : "on foot"}${tempText()}`
  stressStore.publish({ level: load.level, auto: load.auto, frameMs: shown, mode: world.mode, cars: traffic.cars.length, pedestrians: peds.people.length, cpuTemp: temps.cpu, gpuTemp: temps.gpu })
  ;(window as unknown as { __stress: unknown }).__stress = stressStore.get()
  requestAnimationFrame(frame)
}
requestAnimationFrame(frame)
