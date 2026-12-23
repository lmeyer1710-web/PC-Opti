// Block City: a tiny third-person voxel city that doubles as Lathe's graphics stress test. You can walk about, get into
// cars and drive, while the load level keeps the graphics card busy. Nothing here touches the network or the disk.
import {
  DataTexture, DirectionalLight, Fog, Group, HemisphereLight, LinearFilter, Mesh, MeshLambertMaterial,
  PCFSoftShadowMap, PerspectiveCamera, RGBAFormat, Scene, SRGBColorSpace, WebGLRenderer,
} from "three"
import { generateCity, KIND, SIZE } from "./city"
import { buildScenery, cube as scenery_cube, textureFor } from "./scenery"
import { createDemo, type Demo } from "./demo"
import { PassRecorder, type RunResult } from "./passes"
import { stopReason } from "./safety"
import { createEffects } from "./post"
import { skyAt } from "./sky"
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
if (params.get("auto") === "0") load.auto = false

// A sidewalk or road cell near the middle to start on.
{
  const mid = Math.floor(SIZE / 2)
  outer: for (let r = 0; r < mid; r++) for (let dy = -r; dy <= r; dy++) for (let dx = -r; dx <= r; dx++) {
    if (city.at(mid + dx, mid + dy) === KIND.sidewalk) { world.player.x = mid + dx + 0.5; world.player.y = mid + dy + 0.5; break outer }
  }
}

if (params.get("cam") === "car" && traffic.cars.length) { const c = traffic.cars[0]; world.player.x = c.x; world.player.y = c.y; world.toggleCar() }

const scene = new Scene()
const hemi = new HemisphereLight(0xbfd9ff, 0x6a5d4a, 0.7)
const sun = new DirectionalLight(0xfff2d6, 1.6)
sun.castShadow = true
sun.shadow.camera.left = -45; sun.shadow.camera.right = 45; sun.shadow.camera.top = 45; sun.shadow.camera.bottom = -45
sun.shadow.camera.near = 1; sun.shadow.camera.far = 220
sun.shadow.bias = -0.0008
scene.add(hemi, sun, sun.target)
renderer.shadowMap.enabled = true
renderer.shadowMap.type = PCFSoftShadowMap
const camera = new PerspectiveCamera(60, 1, 0.5, 300)
scene.fog = new Fog(0xffffff, 70, 190)

// The sky is a two-colour strip stretched over the screen, rewritten as the day goes by.
const skyPixels = new Uint8Array(2 * 32 * 4)
const skyTexture = new DataTexture(skyPixels, 2, 32, RGBAFormat)
skyTexture.colorSpace = SRGBColorSpace
skyTexture.magFilter = LinearFilter
scene.background = skyTexture

const scenery = buildScenery(scene, city, 1)
const effects = createEffects(renderer, scene, camera)
const cube = scenery_cube

/** A time of day from 0 to 1, from the address (?time=0.5) or starting at mid-morning. The day runs about four minutes. */
const fixedTime = params.get("time")
let timeOfDay = fixedTime !== null ? Number(fixedTime) : 0.38
function applySky(t: number) {
  const k = skyAt(t)
  for (let y = 0; y < 32; y++) {
    // Row 0 is the bottom of the picture: horizon colour, fading to the top colour.
    const f = Math.min(1, y / 24)
    for (let x = 0; x < 2; x++) for (let c = 0; c < 3; c++) skyPixels[(y * 2 + x) * 4 + c] = Math.round((k.horizon[c] + (k.top[c] - k.horizon[c]) * f * f) * 255)
    for (let x = 0; x < 2; x++) skyPixels[(y * 2 + x) * 4 + 3] = 255
  }
  skyTexture.needsUpdate = true
  ;(scene.fog as Fog).color.setRGB(k.horizon[0], k.horizon[1], k.horizon[2])
  sun.color.setRGB(...k.sunColor)
  sun.intensity = Math.max(0.0, k.sun)
  hemi.intensity = k.hemi
  hemi.color.setRGB(k.top[0] * 0.6 + 0.35, k.top[1] * 0.6 + 0.35, k.top[2] * 0.6 + 0.4)
  scenery.setNight(k.night)
  return k
}

const paint = textureFor("carPaint", 1)
function voxelCar(color: number) {
  const g = new Group()
  const part = (w: number, h: number, d: number, x: number, y: number, z: number, mat: MeshLambertMaterial) => {
    const m = new Mesh(cube, mat)
    m.scale.set(w, h, d); m.position.set(x, y, z); m.castShadow = true; g.add(m)
  }
  const body = new MeshLambertMaterial({ color, map: paint })
  part(2.2, 0.7, 1.1, 0, 0.55, 0, body)
  part(1.1, 0.55, 0.95, -0.15, 1.17, 0, new MeshLambertMaterial({ color: 0x9fc4d8, map: textureFor("glass", 1) }))
  for (const sx of [-0.7, 0.7]) for (const sz of [-0.5, 0.5]) part(0.5, 0.5, 0.2, sx, 0.25, sz * 1.1, new MeshLambertMaterial({ color: 0x15171a }))
  for (const sz of [-0.38, 0.38]) {
    part(0.06, 0.16, 0.22, 1.1, 0.6, sz, new MeshLambertMaterial({ color: 0xfff3c4, emissive: 0xfff3c4, emissiveIntensity: 0.6 }))
    part(0.06, 0.16, 0.22, -1.1, 0.6, sz, new MeshLambertMaterial({ color: 0xc0392b, emissive: 0xc0392b, emissiveIntensity: 0.5 }))
  }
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

let preset = params.get("cam")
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
  effects.setSize(innerWidth, innerHeight, s.pixelRatio)
  // ?fx=1 turns the effects on at any level, to look at them in screenshots.
  effects.setLevel(s.occlusion || params.get("fx") === "1", s.bloom || params.get("fx") === "1")
  if (sun.shadow.mapSize.x !== s.shadowSize) { sun.shadow.mapSize.set(s.shadowSize, s.shadowSize); sun.shadow.map?.dispose(); sun.shadow.map = null }
  applied = load.level
}
addEventListener("resize", () => { applied = -1 })

// Temperatures come from the same sensor reader the main window uses. In a browser there is none, so they stay empty.
const temps: { cpu: number | null; gpu: number | null; throttle: number | null } = { cpu: null, gpu: null, throttle: null }
if ((window as unknown as { __TAURI_INTERNALS__?: unknown }).__TAURI_INTERNALS__) {
  const poll = async () => {
    try {
      const { invoke } = await import("@tauri-apps/api/core")
      const t = await invoke<{ cpuTemp: number | null; gpuTemp: number | null; gpuThrottle?: number | null } | null>("get_telemetry")
      temps.cpu = t?.cpuTemp ?? null; temps.gpu = t?.gpuTemp ?? null; temps.throttle = t?.gpuThrottle ?? null
    } catch { temps.cpu = null; temps.gpu = null; temps.throttle = null }
  }
  void poll()
  setInterval(poll, 2000)
}

const tempText = () => {
  if (!(window as unknown as { __TAURI_INTERNALS__?: unknown }).__TAURI_INTERNALS__) return ""
  const f = (v: number | null) => (v === null ? "not available" : `${Math.round(v)} °C`)
  return ` · CPU ${f(temps.cpu)} · GPU ${f(temps.gpu)}`
}
// Two games in one window: the city, and demolition, where a yard of wooden buildings is there to be blown up.
let mode: "city" | "demo" = params.get("mode") === "demolition" ? "demo" : "city"
let demo: Demo | null = null
const demoButtons: HTMLButtonElement[] = []
let debrisBtn!: HTMLButtonElement
const bar = $("bar")
for (const [label, act] of [["Detonate (B)", () => demo?.detonate()], ["Debris", () => { const d = demo?.cycleDebris(); if (d) debrisBtn.textContent = "Debris: " + d }], ["Reset (R)", () => demo?.reset(load.level)], ["Switch game (Tab)", () => setMode(mode === "city" ? "demo" : "city")]] as const) {
  const b = document.createElement("button")
  b.textContent = label
  b.addEventListener("click", act)
  bar.prepend(b)
  if (label === "Debris") { b.textContent = "Debris: auto"; debrisBtn = b }
  demoButtons.push(b)
}
function setMode(m: "city" | "demo") {
  mode = m
  if (m === "demo" && !demo) { demo = createDemo(renderer, canvas); load.auto = false; $("auto").setAttribute("aria-pressed", "false"); const sc = params.get("script"); if (sc) setTimeout(() => demo?.script(sc), 1500) }
  $("help").textContent = m === "demo"
    ? "Click to capture the mouse · look with the mouse, WASD to walk, Shift to run, Space to jump · click to put a charge where the cross-hair points (up to 8) · B sets them all off · R reset · Z undo · V orbit view · Esc frees the mouse · Tab for the city"
    : "WASD move or drive · F get in or out of a car · Q/E or drag to turn the camera · [ ] load level · M auto load · Tab for demolition"
  $("cross").style.display = m === "demo" ? "" : "none"
  demoButtons.slice(0, 3).forEach((b) => { b.style.display = m === "demo" ? "" : "none" })
  runBtn.style.display = m === "demo" ? "none" : ""
}
// A repeatable run: one warm-up thrown away, then three equal passes from the same camera at a fixed load level. It stops by itself
// if the graphics card says it is slowing itself down for heat or power, and there is always a Stop button.
const WARMUP_S = 10, PASS_S = 30, PASSES = 3
let run: PassRecorder | null = null
let runNote = ""
let previousCam: string | null = null
const runBtn = document.createElement("button")
runBtn.textContent = "Repeatable run"
bar.prepend(runBtn)
function endRun(note: string) { runNote = note; run = null; preset = previousCam; runBtn.textContent = "Repeatable run" }
runBtn.addEventListener("click", () => {
  if (run) { run.cancel(); endRun("Run stopped."); return }
  if (mode !== "city") return
  previousCam = preset
  preset = "aerial"
  setAuto(false)
  run = new PassRecorder({ warmupSec: WARMUP_S, passSec: PASS_S, passes: PASSES })
  runBtn.textContent = "Stop run"
  runNote = ""
})
const runText = (r: RunResult) => `Run done: ${r.passes.map((p) => `${p.avgMs.toFixed(1)} ms`).join(", ")} per pass at level ${load.level}. Spread ${r.spreadPct.toFixed(1)}% of the mean. This is a load test, not a score: compare it only with your own earlier runs, at the same level.`
function runStep(ms: number) {
  if (!run) return runNote
  const why = stopReason({ throttle: temps.throttle, gpuTemp: temps.gpu, cpuTemp: temps.cpu })
  if (why) { run.cancel(); endRun(`Stopped to protect the hardware: ${why}`); return runNote }
  run.record(ms)
  if (run.phase === "done") { const r = run.result!; endRun(runText(r)); return runNote }
  const where = run.phase === "warmup" ? "warming up (not counted)" : "measuring"
  const blind = temps.throttle === null ? " This PC can't report whether the card is throttling, so watch the temperature and press Stop if it gets hot." : ""
  return `Run ${Math.round(run.progress * 100)}%, ${where}. Keep this window open and visible.${blind}`
}
addEventListener("keydown", (e) => { if (e.key === "Tab") { e.preventDefault(); setMode(mode === "city" ? "demo" : "city") } })
setMode(mode)

const stats = $("stats")
let last = performance.now(), shown = 0

let shownOnce = false
function frame(now: number) {
  const ms = now - last; last = now
  if (!shownOnce) { shownOnce = true; requestAnimationFrame(() => { $("loading").style.display = "none" }) }
  const dt = Math.min(0.05, ms / 1000)
  if (ms > 0 && ms < 1000) load.record(ms)
  const runInfo = ms > 0 && ms < 1000 ? runStep(ms) : runNote
  if (applied !== load.level || canvas.width === 0) applySettings()

  if (mode === "demo" && demo) {
    demo.frame(dt, load.level)
    shown = load.frameMs || shown
    stats.textContent = `${shown ? Math.round(1000 / shown) + " fps · " + shown.toFixed(0) + " ms · " : ""}load level ${load.level} of ${MAX_LEVEL}${load.auto ? " (auto)" : ""} · ${demo.status()}${tempText()}`
    requestAnimationFrame(frame)
    return
  }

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
  if (preset === "aerial") { (scene.fog as Fog).far = 600; camera.position.set(SIZE / 2 + 42, 62, SIZE / 2 + 58); camera.lookAt(SIZE / 2, 0, SIZE / 2) }
  else if (preset === "street") { camera.position.set(px + Math.cos(yaw) * 6, 2.4, py + Math.sin(yaw) * 6); camera.lookAt(px + 0, 2, py - Math.sin(yaw) * 10) }
  else {
    camera.position.set(px + Math.cos(yaw) * dist, pitchHeight + (world.car ? 2 : 0), py + Math.sin(yaw) * dist)
    camera.lookAt(px, 1.2, py)
  }
  camera.aspect = innerWidth / Math.max(1, innerHeight); camera.updateProjectionMatrix()
  if (fixedTime === null) timeOfDay = (timeOfDay + dt / 240) % 1
  const sky = applySky(timeOfDay)
  sun.position.set(px + sky.sunDir[0] * 90, Math.max(8, sky.sunDir[1] * 90), py + sky.sunDir[2] * 90); sun.target.position.set(px, 0, py)

  const s = settingsFor(load.level)
  for (let i = 0; i < s.passes; i++) effects.render()

  if (load.frameMs) shown = load.frameMs
  if (shown) stats.textContent = `${Math.round(1000 / shown)} fps · ${shown.toFixed(0)} ms · load level ${load.level} of ${MAX_LEVEL}${load.auto ? " (auto)" : ""} · ${world.mode === "drive" ? "driving" : "on foot"}${tempText()}${runInfo ? " · " + runInfo : ""}`
  stressStore.publish({ level: load.level, auto: load.auto, frameMs: shown, mode: world.mode, cars: traffic.cars.length, pedestrians: peds.people.length, cpuTemp: temps.cpu, gpuTemp: temps.gpu })
  ;(window as unknown as { __stress: unknown }).__stress = stressStore.get()
  requestAnimationFrame(frame)
}
requestAnimationFrame(frame)
