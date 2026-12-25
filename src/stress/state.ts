// What the game tells the outside: a small store that the HUD reads and writes. The game owns the numbers; the HUD only
// shows them and sends back "lower the load", "raise it", "auto on or off", the game's own buttons and "stop".
import type { DemoInfo } from "./demo"

export interface StressState {
  /** Load level now, 1 to MAX_LEVEL. */
  level: number
  auto: boolean
  /** Average frame time over the last batch of frames, ms. 0 until the first batch. */
  frameMs: number
  mode: "walk" | "drive"
  cars: number
  pedestrians: number
  /** Temperatures from this PC's sensors, or null when they can't be read (and always null in a browser). Never made up. */
  cpuTemp: number | null
  gpuTemp: number | null
  /** Which of the two games is showing. */
  game: "city" | "demolition"
  /** True until the first frame is drawn. */
  loading: boolean
  /** Why the 3D test can't run, or null when it can. */
  error: string | null
  /** The repeatable run's progress or result, "" when there is none. */
  runNote: string
  /** A repeatable run is in progress. */
  running: boolean
  /** The demolition yard's numbers, or null in the city. */
  demo: DemoInfo | null
}

export interface StressControls {
  setLevel(level: number): void
  setAuto(auto: boolean): void
  switchGame?(): void
  detonate?(): void
  reset?(): void
  cycleDebris?(): void
  /** A render-scale choice: a key of RENDER_PRESETS in upscale.ts. */
  setRenderPreset?(p: string): void
  /** "auto", "main" or a number of threads for the physics. */
  setThreads?(t: string): void
  toggleRun?(): void
  /** Ends the test. */
  stop?(): void
}

type Listener = (s: StressState) => void

const noop = () => {}
const defaults = (c: StressControls): Required<StressControls> => ({ switchGame: noop, detonate: noop, reset: noop, cycleDebris: noop, setRenderPreset: noop, setThreads: noop, toggleRun: noop, stop: noop, ...c })

const sameDemo = (a: DemoInfo | null, b: DemoInfo | null) => {
  if (a === b) return true
  if (!a || !b) return false
  return (Object.keys(b) as (keyof DemoInfo)[]).every((k) => a[k] === b[k]) && Object.keys(a).length === Object.keys(b).length
}

/** True when nothing a listener can see differs. Every field is a plain value except demo, which is compared field by field. */
export function sameState(a: StressState, b: StressState) {
  for (const k of Object.keys(b) as (keyof StressState)[]) {
    if (k === "demo") { if (!sameDemo(a.demo, b.demo)) return false }
    else if (a[k] !== b[k]) return false
  }
  return Object.keys(a).length === Object.keys(b).length
}

export const initialState: StressState = {
  level: 5, auto: true, frameMs: 0, mode: "walk", cars: 0, pedestrians: 0, cpuTemp: null, gpuTemp: null,
  game: "city", loading: true, error: null, runNote: "", running: false, demo: null,
}

class Store {
  private state: StressState = initialState
  private listeners = new Set<Listener>()
  private _controls: Required<StressControls> = defaults({ setLevel: noop, setAuto: noop })

  /** What the HUD's buttons call. Anything the game leaves out does nothing. */
  get controls(): Required<StressControls> { return this._controls }
  set controls(c: StressControls) { this._controls = defaults(c) }

  get(): StressState { return this.state }
  /** Called by the game each frame. Listeners hear about it only when something changed. */
  publish(next: StressState) {
    if (sameState(this.state, next)) return
    this.state = next
    this.listeners.forEach((l) => l(next))
  }
  /** Changes a few fields and keeps the rest, for news that doesn't come with a frame (the error, the loading screen). */
  patch(part: Partial<StressState>) { this.publish({ ...this.state, ...part }) }
  subscribe(l: Listener) { this.listeners.add(l); return () => { this.listeners.delete(l) } }
}

export const stressStore = new Store()
