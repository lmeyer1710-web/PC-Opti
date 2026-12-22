// What the game tells the outside: a small store that the HUD reads and writes. The game owns the numbers; the HUD only
// shows them and sends back "lower the load", "raise it", "auto on or off" and "stop".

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
}

export interface StressControls {
  setLevel(level: number): void
  setAuto(auto: boolean): void
}

type Listener = (s: StressState) => void

class Store {
  private state: StressState = { level: 5, auto: true, frameMs: 0, mode: "walk", cars: 0, pedestrians: 0, cpuTemp: null, gpuTemp: null }
  private listeners = new Set<Listener>()
  controls: StressControls = { setLevel() {}, setAuto() {} }

  get(): StressState { return this.state }
  /** Called by the game each frame. Listeners hear about it only when something changed. */
  publish(next: StressState) {
    const a = this.state
    if (a.level === next.level && a.auto === next.auto && a.frameMs === next.frameMs && a.mode === next.mode && a.cars === next.cars && a.pedestrians === next.pedestrians && a.cpuTemp === next.cpuTemp && a.gpuTemp === next.gpuTemp) return
    this.state = next
    this.listeners.forEach((l) => l(next))
  }
  subscribe(l: Listener) { this.listeners.add(l); return () => { this.listeners.delete(l) } }
}

export const stressStore = new Store()
