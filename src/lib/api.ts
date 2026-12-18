// Typed API for everything that touches the system. In the browser (npm run dev) it
// returns realistic mock data; the Tauri build will route the same calls to Rust
// commands (registry, services, power plans, NVAPI) later.

export type Risk = "low" | "medium" | "high"
export type TweakStatus = "applied" | "not-applied" | "unavailable"
export type Category = "Power" | "GPU / NVIDIA" | "CPU / AMD" | "Network" | "Windows services" | "Visual effects"
export type ChangeKind = "registry" | "service" | "powercfg" | "nvidia" | "setting"

export interface Change {
  kind: ChangeKind
  target: string
  from: string
  to: string
}

export interface Tweak {
  id: string
  name: string
  category: Category
  summary: string
  risk: Risk
  status: TweakStatus
  unavailableReason?: string
  changes: Change[]
}

export interface SystemInfo {
  cpu: string
  gpu: string
  ramGb: number
  ramType: string
  ramSpeed: number
  windows: string
  gpuDriver: string
  chipsetDriver: string
  powerPlan: string
}

export interface Telemetry {
  t: number
  cpuTemp: number
  cpuLoad: number
  cpuClock: number
  gpuTemp: number
  gpuLoad: number
  gpuClock: number
  ramUsedGb: number
}

export interface SystemScore {
  score: number
  reason: string
}

export interface GameProfile {
  sessionTweaks: Record<string, boolean>
  nvidia: Record<string, boolean>
  cpu: Record<string, boolean>
}

export interface Game {
  id: string
  name: string
  store: "Steam" | "Epic" | "Battle.net" | "EA"
  exe: string
  lastPlayed: string
  profileActive: boolean
  profile: GameProfile
}

export interface RestorePoint {
  id: string
  created: string
  description: string
  type: "Manual" | "Before change" | "Daily"
  sizeMb: number
}

export interface LogEntry {
  id: string
  time: string
  area: ChangeKind
  target: string
  from: string
  to: string
  reverted: boolean
}

export interface Settings {
  startWithWindows: boolean
  restorePointFirst: boolean
  refreshMs: number
  tempUnit: "C" | "F"
  gameWatcher: boolean
  claudeKey: string
}

export interface ApplyOptions {
  createRestorePoint: boolean
  onProgress?: (done: number, total: number, label: string) => void
}

export const isTauri = () => typeof window !== "undefined" && "__TAURI_INTERNALS__" in window

const wait = (ms: number) => new Promise((r) => setTimeout(r, ms))
const clamp = (v: number, lo: number, hi: number) => Math.min(hi, Math.max(lo, v))
const stamp = (d: Date) =>
  `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")} ${String(d.getHours()).padStart(2, "0")}:${String(d.getMinutes()).padStart(2, "0")}:${String(d.getSeconds()).padStart(2, "0")}`

// ---------------------------------------------------------------- mock data

const system: SystemInfo = {
  cpu: "AMD Ryzen 7 7800X3D",
  gpu: "NVIDIA GeForce RTX 3080",
  ramGb: 32,
  ramType: "DDR5",
  ramSpeed: 6000,
  windows: "Windows 11 Pro 24H2",
  gpuDriver: "591.44",
  chipsetDriver: "AMD 7.06.02.123",
  powerPlan: "Ultimate Performance",
}

const MMCSS = "HKLM\\SOFTWARE\\Microsoft\\Windows NT\\CurrentVersion\\Multimedia\\SystemProfile"

const tweaks: Tweak[] = [
  { id: "power-plan", name: "Ultimate Performance plan", category: "Power", summary: "Switches the active power plan; CPU stays at boost clocks", risk: "low", status: "applied",
    changes: [{ kind: "powercfg", target: "Active scheme", from: "Balanced (381b4222…)", to: "Ultimate Performance (e9a42b02…)" }] },
  { id: "power-throttling", name: "Power throttling off", category: "Power", summary: "Stops Windows slowing background apps like voice chat", risk: "low", status: "not-applied",
    changes: [{ kind: "registry", target: "HKLM\\SYSTEM\\CurrentControlSet\\Control\\Power\\PowerThrottling\\PowerThrottlingOff", from: "(not set)", to: "1" }] },
  { id: "usb-suspend", name: "USB selective suspend off", category: "Power", summary: "Keeps mouse and headset from dropping out", risk: "low", status: "not-applied",
    changes: [{ kind: "powercfg", target: "USB settings > selective suspend", from: "Enabled", to: "Disabled" }] },
  { id: "hags", name: "Hardware-accelerated GPU scheduling", category: "GPU / NVIDIA", summary: "Lets the GPU manage its own memory queue", risk: "low", status: "applied",
    changes: [{ kind: "registry", target: "HKLM\\SYSTEM\\CurrentControlSet\\Control\\GraphicsDrivers\\HwSchMode", from: "1", to: "2" }] },
  { id: "nv-power", name: "Prefer maximum performance", category: "GPU / NVIDIA", summary: "NVIDIA power management mode for all games", risk: "low", status: "not-applied",
    changes: [{ kind: "nvidia", target: "Base profile > Power management mode", from: "Normal", to: "Prefer maximum performance" }] },
  { id: "nv-latency", name: "Low Latency Mode: On", category: "GPU / NVIDIA", summary: "Limits queued frames to cut input lag", risk: "low", status: "not-applied",
    changes: [{ kind: "nvidia", target: "Base profile > Low Latency Mode", from: "Off", to: "On" }] },
  { id: "framegen", name: "Frame generation mod (dlssg-to-fsr3)", category: "GPU / NVIDIA", summary: "Adds FSR 3 frame generation to DLSS 3 games", risk: "medium", status: "not-applied",
    changes: [{ kind: "setting", target: "Game folder > version.dll, dlssg_to_fsr3_amd_is_better.dll", from: "(absent)", to: "Installed with backup" }] },
  { id: "x3d-pin", name: "X3D cache-CCD pinning", category: "CPU / AMD", summary: "Keeps games on the V-Cache cores", risk: "low", status: "unavailable",
    unavailableReason: "The 7800X3D has a single CCD, so there is nothing to pin.", changes: [] },
  { id: "mmcss", name: "Game scheduling priority (MMCSS)", category: "CPU / AMD", summary: "Raises CPU and GPU priority for game threads", risk: "medium", status: "not-applied",
    changes: [
      { kind: "registry", target: `${MMCSS}\\SystemResponsiveness`, from: "20", to: "10" },
      { kind: "registry", target: `${MMCSS}\\Tasks\\Games\\GPU Priority`, from: "8", to: "8" },
      { kind: "registry", target: `${MMCSS}\\Tasks\\Games\\Priority`, from: "2", to: "6" },
      { kind: "registry", target: `${MMCSS}\\Tasks\\Games\\Scheduling Category`, from: "Medium", to: "High" },
    ] },
  { id: "timer-res", name: "Global timer resolution requests", category: "CPU / AMD", summary: "Lets a game's 0.5 ms timer apply system-wide", risk: "medium", status: "not-applied",
    changes: [{ kind: "registry", target: "HKLM\\SYSTEM\\CurrentControlSet\\Control\\Session Manager\\kernel\\GlobalTimerResolutionRequests", from: "(not set)", to: "1" }] },
  { id: "net-throttle", name: "Network throttling off", category: "Network", summary: "Removes the multimedia packet cap", risk: "low", status: "applied",
    changes: [{ kind: "registry", target: `${MMCSS}\\NetworkThrottlingIndex`, from: "10", to: "0xFFFFFFFF" }] },
  { id: "dns", name: "Faster DNS (1.1.1.1)", category: "Network", summary: "Measured 31 ms faster than your ISP's resolver", risk: "low", status: "not-applied",
    changes: [{ kind: "setting", target: "Ethernet > IPv4 DNS servers", from: "Automatic (DHCP)", to: "1.1.1.1, 1.0.0.1" }] },
  { id: "sysmain", name: "SysMain on demand", category: "Windows services", summary: "Stops prefetching while a game is running", risk: "medium", status: "not-applied",
    changes: [{ kind: "service", target: "SysMain", from: "Automatic", to: "Manual" }] },
  { id: "dvr", name: "Xbox Game Bar background recording off", category: "Windows services", summary: "Stops automatic clip capture", risk: "low", status: "applied",
    changes: [{ kind: "registry", target: "HKCU\\System\\GameConfigStore\\GameDVR_Enabled", from: "1", to: "0" }] },
  { id: "diagtrack", name: "Connected User Experiences paused while gaming", category: "Windows services", summary: "Pauses telemetry uploads during sessions", risk: "high", status: "not-applied",
    changes: [{ kind: "service", target: "DiagTrack", from: "Automatic", to: "Manual (resumed after the game)" }] },
  { id: "visual-perf", name: "Visual effects for performance", category: "Visual effects", summary: "Turns off window animations and shadows", risk: "low", status: "not-applied",
    changes: [{ kind: "registry", target: "HKCU\\...\\Explorer\\VisualEffects\\VisualFXSetting", from: "0", to: "2" }] },
  { id: "transparency", name: "Transparency off", category: "Visual effects", summary: "Disables acrylic blur in the taskbar and Start", risk: "low", status: "not-applied",
    changes: [{ kind: "registry", target: "HKCU\\...\\Themes\\Personalize\\EnableTransparency", from: "1", to: "0" }] },
]

const defaultProfile = (): GameProfile => ({
  sessionTweaks: { "Performance power plan while playing": true, "Close browsers and launchers": false, "Calm background apps that hog the CPU": true, "Pause Windows Update": true },
  nvidia: { "Low Latency Mode: On": true, "Prefer maximum performance": true, "FPS cap at 141": false },
  cpu: { "Game priority: Above normal": true, "Pin to cache CCD": false },
})

const games: Game[] = [
  { id: "cp2077", name: "Cyberpunk 2077", store: "Steam", exe: "Cyberpunk2077.exe", lastPlayed: "2026-12-17 22:41", profileActive: true, profile: defaultProfile() },
  { id: "bg3", name: "Baldur's Gate 3", store: "Steam", exe: "bg3_dx11.exe", lastPlayed: "2026-12-15 20:03", profileActive: true, profile: defaultProfile() },
  { id: "fortnite", name: "Fortnite", store: "Epic", exe: "FortniteClient-Win64-Shipping.exe", lastPlayed: "2026-12-14 19:12", profileActive: false, profile: defaultProfile() },
  { id: "ow2", name: "Overwatch 2", store: "Battle.net", exe: "Overwatch.exe", lastPlayed: "2026-12-12 21:30", profileActive: false, profile: defaultProfile() },
  { id: "hd2", name: "Helldivers 2", store: "Steam", exe: "helldivers2.exe", lastPlayed: "2026-12-09 23:55", profileActive: true, profile: defaultProfile() },
  { id: "fc25", name: "EA Sports FC 25", store: "EA", exe: "FC25.exe", lastPlayed: "2026-11-30 18:20", profileActive: false, profile: defaultProfile() },
]

const restorePoints: RestorePoint[] = ([
  { id: "rp4", created: "2026-12-18 02:10:44", description: "PC-Opti: before 3 changes", type: "Before change", sizeMb: 412 },
  { id: "rp3", created: "2026-12-17 03:17:02", description: "PC-Opti daily", type: "Daily", sizeMb: 388 },
  { id: "rp2", created: "2026-12-17 21:58:19", description: "PC-Opti: before Optimize everything", type: "Before change", sizeMb: 1204 },
  { id: "rp1", created: "2026-12-16 18:02:51", description: "Manual restore point", type: "Manual", sizeMb: 960 },
] as RestorePoint[]).sort((a, b) => b.created.localeCompare(a.created))

let log: LogEntry[] = [
  { id: "l9", time: "2026-12-18 02:10:51", area: "registry", target: "HKLM\\…\\GraphicsDrivers\\HwSchMode", from: "1", to: "2", reverted: false },
  { id: "l8", time: "2026-12-18 02:10:50", area: "registry", target: `${MMCSS}\\NetworkThrottlingIndex`, from: "10", to: "0xFFFFFFFF", reverted: false },
  { id: "l7", time: "2026-12-18 02:10:50", area: "registry", target: "HKCU\\System\\GameConfigStore\\GameDVR_Enabled", from: "1", to: "0", reverted: false },
  { id: "l6", time: "2026-12-17 21:58:40", area: "powercfg", target: "Active scheme", from: "Balanced", to: "Ultimate Performance", reverted: false },
  { id: "l5", time: "2026-12-17 21:58:39", area: "nvidia", target: "Cyberpunk2077.exe > Low Latency Mode", from: "Off", to: "On", reverted: false },
  { id: "l4", time: "2026-12-17 21:58:38", area: "service", target: "SysMain", from: "Automatic", to: "Manual", reverted: true },
  { id: "l3", time: "2026-12-16 18:05:12", area: "setting", target: "Display 1 > refresh rate", from: "60 Hz", to: "165 Hz", reverted: false },
  { id: "l2", time: "2026-12-16 18:04:59", area: "registry", target: "HKCU\\Control Panel\\Mouse\\MouseSpeed", from: "1", to: "0", reverted: false },
  { id: "l1", time: "2026-12-16 18:04:59", area: "registry", target: "HKCU\\Control Panel\\Mouse\\MouseThreshold1", from: "6", to: "0", reverted: false },
]

let settings: Settings = { startWithWindows: true, restorePointFirst: true, refreshMs: 1000, tempUnit: "C", gameWatcher: true, claudeKey: "" }

// ---------------------------------------------------------------- telemetry

let last: Telemetry = { t: Date.now(), cpuTemp: 62, cpuLoad: 38, cpuClock: 4950, gpuTemp: 58, gpuLoad: 71, gpuClock: 1905, ramUsedGb: 14.2 }
const walk = (v: number, step: number, lo: number, hi: number) => clamp(v + (Math.random() - 0.5) * step, lo, hi)

function nextSample(): Telemetry {
  const cpuLoad = walk(last.cpuLoad, 14, 8, 96)
  const gpuLoad = walk(last.gpuLoad, 12, 20, 99)
  last = {
    t: Date.now(),
    cpuLoad,
    gpuLoad,
    cpuTemp: clamp(last.cpuTemp + (44 + cpuLoad * 0.36 - last.cpuTemp) * 0.15 + (Math.random() - 0.5), 40, 89),
    gpuTemp: clamp(last.gpuTemp + (38 + gpuLoad * 0.34 - last.gpuTemp) * 0.12 + (Math.random() - 0.5), 35, 83),
    cpuClock: Math.round(clamp(4400 + cpuLoad * 6 + (Math.random() - 0.5) * 80, 3800, 5050)),
    gpuClock: Math.round(clamp(1650 + gpuLoad * 2.8 + (Math.random() - 0.5) * 40, 1400, 1980)),
    ramUsedGb: clamp(last.ramUsedGb + (Math.random() - 0.5) * 0.2, 11, 18),
  }
  return last
}

/** Seeds 60 s of history so the graph is full on first paint. */
export function getTelemetryHistory(seconds = 60): Telemetry[] {
  const out: Telemetry[] = []
  for (let i = 0; i < seconds; i++) out.push({ ...nextSample(), t: Date.now() - (seconds - i) * 1000 })
  return out
}

export function subscribeTelemetry(cb: (s: Telemetry) => void, intervalMs = settings.refreshMs): () => void {
  const id = setInterval(() => cb(nextSample()), intervalMs)
  return () => clearInterval(id)
}

// ---------------------------------------------------------------- calls

export const api = {
  async getSystemInfo(): Promise<SystemInfo> { return { ...system } },
  async getScore(): Promise<SystemScore> {
    return { score: 86, reason: "XMP on, driver current. Resizable BAR is off." }
  },
  async getTweaks(): Promise<Tweak[]> { return tweaks.map((t) => ({ ...t })) },

  async applyTweaks(ids: string[], opts: ApplyOptions): Promise<void> {
    const todo = tweaks.filter((t) => ids.includes(t.id) && t.status !== "unavailable")
    const total = todo.length + (opts.createRestorePoint ? 1 : 0)
    let done = 0
    if (opts.createRestorePoint) {
      opts.onProgress?.(done, total, "Creating restore point")
      await wait(700)
      restorePoints.unshift({ id: `rp${Date.now()}`, created: stamp(new Date()), description: `PC-Opti: before ${todo.length} changes`, type: "Before change", sizeMb: 400 })
      done++
    }
    for (const t of todo) {
      opts.onProgress?.(done, total, t.name)
      await wait(350)
      t.status = "applied"
      for (const c of t.changes) log.unshift({ id: `l${Date.now()}${Math.random()}`, time: stamp(new Date()), area: c.kind, target: c.target, from: c.from, to: c.to, reverted: false })
      done++
    }
    opts.onProgress?.(done, total, "Done")
  },

  async getGames(): Promise<Game[]> { return games.map((g) => ({ ...g, profile: structuredClone(g.profile) })) },
  async saveProfile(id: string, profile: GameProfile): Promise<void> {
    const g = games.find((x) => x.id === id)
    if (g) { g.profile = structuredClone(profile); g.profileActive = true }
    await wait(150)
  },

  async getRestorePoints(): Promise<RestorePoint[]> { return restorePoints.map((r) => ({ ...r })) },
  async createRestorePoint(description = "Manual restore point"): Promise<void> {
    await wait(600)
    restorePoints.unshift({ id: `rp${Date.now()}`, created: stamp(new Date()), description, type: "Manual", sizeMb: 380 })
  },
  async restore(_id: string): Promise<void> { await wait(400) },

  async getLog(): Promise<LogEntry[]> { return log.map((l) => ({ ...l })) },
  async revert(id: string): Promise<void> {
    await wait(250)
    log = log.map((l) => (l.id === id ? { ...l, reverted: true } : l))
  },

  async getSettings(): Promise<Settings> { return { ...settings } },
  async saveSettings(s: Settings): Promise<void> { settings = { ...s }; await wait(150) },
}

/** True when a tweak edits the registry or a service and must be confirmed first. */
export const needsConfirmation = (t: Tweak) => t.changes.some((c) => c.kind === "registry" || c.kind === "service")
