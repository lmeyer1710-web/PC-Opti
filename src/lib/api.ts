// Typed API for everything that touches the system. In the browser (npm run dev) it
// returns realistic mock data; the Tauri build will route the same calls to Rust
// commands (registry, services, power plans, NVAPI) later.

import { sampleHistory, type TweakChange } from "@/lib/tweakHistory"
import { sampleSelfCheck, type SelfCheckRow } from "@/lib/selfCheck"
import type { NetStatus, NetSummary } from "@/lib/netLog"
import { sampleFastStartup, samplePageFile, sampleRestoreCheck, sampleVram, type FastStartupView, type PageFileView, type RestoreCheckView, type VramView } from "@/lib/pcFacts"
import { sampleComparison, type Comparison } from "@/lib/scanCompare"
import { sampleUnlogged, type UnloggedValue } from "@/lib/unlogged"
import { sampleCrashes, type CrashGroup, type ProblemDay } from "@/lib/crashes"
import { sampleInventory, type DeviceInventory } from "@/lib/deviceInventory"
import { sampleDigest, sampleProblemDays, sampleReliability, sampleStartupEntries, type ErrorDigest, type ReliabilityTimeline, type StartupEntries } from "@/lib/extras"
import { sampleReset, sampleScans, sampleSinceFine, sampleTimeline, type ResetTweak, type ScanPoint, type SinceFine, type TimelineEvent } from "@/lib/history"
import { getAutoFixLevel, sampleReport, setAutoFixLevel, stepNames, type AutoFixLevel, type IgnoredFinding, type ReappearedFinding, type ScanFinding, type ScanOptions, type ScanReport, type Scenario } from "@/lib/scan"
import { sampleBackups, sampleUpgrades, type GameUpgrade, type UpgradeBackup } from "@/lib/upgrades"
import { scenarioParam } from "@/lib/nav"
import { sampleAlerts, type AlertsView } from "@/lib/alerts"
import { sampleShortcuts, type SettingsShortcut } from "@/lib/settingsLinks"
import type { SupportCard } from "@/lib/support"
import { sampleStartup, type StartupItem, type StartupList } from "@/lib/startup"
import { sampleDriveLatency, sampleDriveStatus, type DriveLatencyStatus, type DriveLatencyView } from "@/lib/driveLatency"
import { SPEED_LABEL, sampleSpeed, type SavedSpeed, type SpeedProgress } from "@/lib/pcSpeed"
import type { PendingRestart } from "@/lib/restart"
import { sampleDiskReport, sampleGameSaves, sampleReadiness, sampleSaveStatus, sampleTools, type DiskReport, type GameReadiness, type GameSaves, type GameTool, type SaveBackup, type SaveListStatus } from "@/lib/gameExtras"
import { setMotionSetting } from "@/lib/motion"
import { getTempUnit, resetDisplayDefaults, saveRefreshMs, savedRefreshMs, setTempUnit } from "./units"

export { toAppError } from "@/lib/appError"
export type { AppError, ErrorCode } from "@/lib/appError"

export type Risk = "low" | "medium" | "high"
export type TweakStatus = "applied" | "not-applied" | "unavailable"
export type Category = "Power" | "GPU / NVIDIA" | "CPU / AMD" | "Network" | "Windows services" | "Visual effects"
export type ChangeKind = "registry" | "service" | "powercfg" | "nvidia" | "setting" | "startup"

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
  recommended?: boolean
  status: TweakStatus
  /** Set when the evidence does not support changing it: the screen shows this text and no checkbox. */
  advice?: string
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

/** A live sample. A null field means the PC doesn't report it (shown as a dash, never guessed). */
export interface Telemetry {
  t: number
  cpuTemp: number | null
  cpuLoad: number | null
  cpuClock: number | null
  gpuTemp: number | null
  gpuLoad: number | null
  gpuClock: number | null
  ramUsedGb: number | null
  /** What the graphics card is drawing, from the card itself. Not the whole PC, and not the processor. */
  gpuPowerW?: number | null
}

/** What Lathe itself uses: its own process plus the web view processes it started. */
export interface SelfCost {
  processes: number
  memoryMb: number
  /** Percent of one core since the last look; null on the first look. */
  cpuPercent: number | null
  memoryBudgetMb: number
  cpuBudgetPercent: number
  overBudget: boolean
  /** Only the browser sample sets this; the desktop app measures. */
  sample?: boolean
}

export interface ScoreFactor {
  label: string
  points: number
  max: number
  findingId?: string
}

export interface SystemScore {
  score: number
  reason: string
  factors: ScoreFactor[]
}

export type Severity = "problem" | "warn" | "info" | "ok"
export type FixKind = "auto" | "bios" | "manual"

export interface HealthFinding {
  id: string
  area: "Display" | "Memory" | "GPU" | "CPU" | "Storage" | "Windows" | "Network"
  check: string
  severity: Severity
  detail: string
  fix: string
  fixKind?: FixKind
  changes?: Change[]
}

export interface BenchmarkRun {
  id: string
  game: string
  label: string
  when: string
  avgFps: number
  low1Fps: number
  low01Fps: number
  stutters: number
  latencyMs: number
  frameTimes: number[]
  tweaks: string[]
}

export interface Activity {
  time: string
  text: string
  link?: "restore" | "health" | "benchmarks" | "fans"
}

export interface GameProfile {
  /** Registry tweaks the game watcher switches on while the game runs, keyed by tweak id. */
  registry: Record<string, boolean>
  sessionTweaks: Record<string, boolean>
  nvidia: Record<string, boolean>
  cpu: Record<string, boolean>
}

/** Registry tweaks a profile can turn on per game (the id is the tweak id in the backend). */
export const SESSION_TWEAKS: Record<string, string> = {}
/** Tweaks a saved profile used to switch while a game ran. They are advice only now, so they are dropped from profiles. */
const RETIRED_SESSION_TWEAKS = ["dvr", "mmcss", "power-throttling", "net-throttle", "timer-res", "visual-perf", "transparency"]

export interface Game {
  id: string
  name: string
  /** Where it was found: Steam, Epic, Xbox, EA, Rockstar, Other... */
  store: string
  exe: string
  /** "YYYY-MM-DD HH:MM", or "" when the store does not record it. */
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

/** One thing the first scan reads. `admin` is "some" (part needs administrator rights) or "unverified" (not yet tested on a real PC). */
export interface FirstScanItem { area: string; reads: string; admin: "some" | "unverified"; collectors: string[] }

export interface FanCurvePoint { tempC: number; duty: number }
export interface FanPlanFan {
  fan: string
  role: string
  floor: number | null
  loadDuty: number
  cpuEffect: string
  gpuEffect: string
  follow: "CPU" | "GPU" | ""
  curve: FanCurvePoint[]
}
export interface FanPlan {
  when: string
  load: "Cpu" | "Gpu" | "Game"
  targets: { cpu: number; gpu: number; cpuLimit: number; gpuLimit: number }
  predictedCpu: number
  predictedGpu: number | null
  fans: FanPlanFan[]
}
export interface FanStatus {
  admin: boolean
  /** The sensor library (LibreHardwareMonitor) is downloaded. */
  library: boolean
  /** The signed PawnIO driver is installed. */
  pawnIO: boolean
  testRunning: boolean
  progress: string
  error: string
  service: { installed: boolean; running: boolean; cpu: number | null; gpu: number | null; fans: { fan: string; duty: number }[] }
  plan: FanPlan | null
}
export type TestLoad = "cpu" | "gpu" | "game"
export interface FanTestOptions { load: TestLoad; cpuTarget: number; gpuTarget: number }

export interface Settings {
  startWithWindows: boolean
  restorePointFirst: boolean
  refreshMs: number
  tempUnit: "C" | "F"
  gameWatcher: boolean
  /** Install updates without asking. */
  autoUpdate: boolean
}

export interface UpdateStatus {
  current: string
  autoInstall: boolean
  state: "idle" | "checking" | "upToDate" | "available" | "installing" | "error"
  latest: string | null
  message: string
  /** "Install now" can be offered. */
  canInstall: boolean
}

export interface ChangelogInfo {
  version: string
  tag: string
  /** Markdown from the GitHub release; null when it could not be loaded. */
  body: string | null
}

export interface ApplyOptions {
  createRestorePoint: boolean
  onProgress?: (done: number, total: number, label: string) => void
}

export interface ScanHooks {
  onStep: (index: number, total: number, label: string) => void
  /** Shows the exact text and resolves true to send it to Claude, false to skip Claude. */
  confirmSend: (text: string) => Promise<boolean>
  signal?: AbortSignal
}

export const isTauri = () => typeof window !== "undefined" && "__TAURI_INTERNALS__" in window

/**
 * Sample data exists only for the browser preview, where every screen says so. The desktop app shows
 * what the PC really reports, or an honest "not available". Nothing in the desktop app may be made up:
 * `src/lib/noMock.test.tsx` fails if an api call returns browser sample data there.
 */
const SAMPLE_SUPPORT_REPORT = [
  "SAMPLE REPORT, not from this PC",
  "Lathe support report",
  "",
  "Refresh rate: Display 1 runs at 60 Hz but supports 165 Hz at 2560x1440. State: fixed by Lathe.",
  "Wi-Fi: 3 drops in 7 days, all after the driver changed (network-1).",
  "Could not be checked: GPU temperature limits (no admin rights).",
  "Changes Lathe made: Hardware-accelerated GPU scheduling, off to on.",
].join("\n")
let upgradeState: GameUpgrade[] = structuredClone(sampleUpgrades)
let backupState: UpgradeBackup[] = structuredClone(sampleBackups)

let startupState: StartupList = structuredClone(sampleStartup)
let driveLatencyOn = true
let speedState: SavedSpeed[] = structuredClone(sampleSpeed)
let speedAbort = false
let toolState: GameTool[] = structuredClone(sampleTools)
let savesState: GameSaves = structuredClone(sampleGameSaves)
let alertsSample: AlertsView = structuredClone(sampleAlerts)
const alertsState = (): AlertsView => structuredClone(alertsSample)
const dropAlert = (key: string): AlertsView => { const alerts = alertsSample.alerts.filter((a) => a.key !== key); return { ...alertsSample, alerts, count: alerts.length } }

async function call<T>(cmd: string, args?: Record<string, unknown>): Promise<T> {
  const { invoke } = await import("@tauri-apps/api/core")
  return invoke<T>(cmd, args)
}

let fineAt: string | null = sampleScans[0].takenAt
const abortError = () => new DOMException("Scan cancelled", "AbortError")

async function invokeText<T>(cmd: string, args?: Record<string, unknown>): Promise<T> {
  try { return await call<T>(cmd, args) } catch (e) { throw e instanceof Error ? e : new Error(String(e)) }
}

/** The report the desktop app is showing, kept so applying, undoing and resuming can update its fixes in place. */
let realReport: ScanReport | null = null
interface FixResult { id: string; state: ScanFinding["state"]; notes: string[] }
interface ApplyDone { results: FixResult[]; gameRunning: boolean }

/** Desktop app: the collector, then fixes that the saved setting allows, then (if allowed) Claude's opinions. */
async function runRealScan(o: ScanOptions, hooks: ScanHooks): Promise<ScanReport> {
  const names = stepNames(o)
  const claudeIdx = names.indexOf("Claude")
  const lastCollect = claudeIdx >= 0 ? claudeIdx - 1 : names.length - 1
  let i = 0
  hooks.onStep(0, names.length, names[0])
  const timer = setInterval(() => {
    if (i < lastCollect) { i++; hooks.onStep(i, names.length, names[i]) }
  }, 4000)
  const stop = () => { void call("scan_cancel").catch(() => undefined) }
  hooks.signal?.addEventListener("abort", stop, { once: true })
  let res: { report: ScanReport; sentText: string | null; claudeStatus: ScanReport["claude"]; fixNotes?: string[]; ignored?: IgnoredFinding[]; reappeared?: ReappearedFinding[] }
  try {
    res = await invokeText("scan_collect", { options: o })
  } catch (e) {
    // Cancel kills the collector, which makes scan_collect fail on purpose: that is not an error to show.
    if (hooks.signal?.aborted) throw abortError()
    throw e
  } finally { clearInterval(timer); hooks.signal?.removeEventListener("abort", stop) }
  if (hooks.signal?.aborted) throw abortError()
  const report = res.report
  report.fixNotes = res.fixNotes ?? []
  report.ignored = res.ignored ?? []
  report.reappeared = res.reappeared ?? []
  report.claude = "off"
  if (o.ai && res.claudeStatus === "nokey") report.claude = "nokey"
  else if (o.ai && res.sentText != null) {
    if (claudeIdx >= 0) hooks.onStep(claudeIdx, names.length, names[claudeIdx])
    const agreed = await hooks.confirmSend(res.sentText)
    if (hooks.signal?.aborted) throw abortError()
    if (agreed) {
      const r = await invokeText<{ opinions: ScanReport["opinions"]; claude: ScanReport["claude"]; note: string | null }>("scan_claude")
      if (hooks.signal?.aborted) throw abortError()
      report.opinions = r.opinions
      report.claude = r.claude
    }
  }
  realReport = structuredClone(report)
  return report
}

/** Folds what the desktop app did into the report on screen. */
function mergeFixResults(done: ApplyDone): ScanReport {
  if (!realReport) throw new Error("No scan.")
  const r = realReport
  for (const x of done.results) {
    const f = r.findings.find((y) => y.id === x.id)
    if (f) f.state = x.state
  }
  r.gameRunning = done.gameRunning
  r.fixNotes = done.results.flatMap((x) => x.notes)
  return structuredClone(r)
}

interface RealTweak { id: string; status: "applied" | "not-applied"; changes: Change[] }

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
  { id: "power-plan", advice: `Advice only. A Microsoft answer says gamers won't see a large boost, and on a desktop it mainly adds heat and power use. The Power plan view shows what is active.`, name: "Ultimate Performance plan", category: "Power", summary: "Switches the active power plan", risk: "low", status: "applied",
    changes: [{ kind: "powercfg", target: "Active scheme", from: "Balanced (381b4222…)", to: "Ultimate Performance (e9a42b02…)" }] },
  { id: "power-throttling", advice: `Advice only until a source is found. No measured effect has been found.`, name: "Power throttling off", category: "Power", summary: "Stops Windows slowing background apps like voice chat", risk: "low", status: "not-applied",
    changes: [{ kind: "registry", target: "HKLM\\SYSTEM\\CurrentControlSet\\Control\\Power\\PowerThrottling\\PowerThrottlingOff", from: "(not set)", to: "1" }] },
  { id: "hags", advice: `Advice only. Tom's Hardware tested it and called it a wash: within 1% on average, up to about 5% in one game, worse in another.`, name: "Hardware-accelerated GPU scheduling", category: "GPU / NVIDIA", summary: "Lets the GPU manage its own memory queue", risk: "low", status: "applied",
    changes: [{ kind: "registry", target: "HKLM\\SYSTEM\\CurrentControlSet\\Control\\GraphicsDrivers\\HwSchMode", from: "1", to: "2" }] },
  { id: "nv-latency", advice: `Advice only. NVIDIA says to turn on Reflex in the game itself; the driver's low latency mode is the next best option and Reflex overrides it.`, name: "Low Latency Mode: On", category: "GPU / NVIDIA", summary: "Limits queued frames to cut input lag", risk: "low", status: "not-applied",
    changes: [{ kind: "nvidia", target: "Base profile > Low Latency Mode", from: "Off", to: "On" }] },
  { id: "mmcss", advice: `Advice only until a source is found. No measured effect has been found.`, name: "Game scheduling priority (MMCSS)", category: "CPU / AMD", summary: "Raises CPU and GPU priority for game threads", risk: "medium", status: "not-applied",
    changes: [
      { kind: "registry", target: `${MMCSS}\\SystemResponsiveness`, from: "20", to: "10" },
      { kind: "registry", target: `${MMCSS}\\Tasks\\Games\\GPU Priority`, from: "8", to: "8" },
      { kind: "registry", target: `${MMCSS}\\Tasks\\Games\\Priority`, from: "2", to: "6" },
      { kind: "registry", target: `${MMCSS}\\Tasks\\Games\\Scheduling Category`, from: "Medium", to: "High" },
    ] },
  { id: "timer-res", advice: `Advice only. Microsoft and Bitsum report no gain, or worse, from forcing the timer resolution.`, name: "Global timer resolution requests", category: "CPU / AMD", summary: "Lets a game's 0.5 ms timer apply system-wide", risk: "medium", status: "not-applied",
    changes: [{ kind: "registry", target: "HKLM\\SYSTEM\\CurrentControlSet\\Control\\Session Manager\\kernel\\GlobalTimerResolutionRequests", from: "(not set)", to: "1" }] },
  { id: "net-throttle", advice: `Advice only. Independent research says disabling it does not help game latency and can increase network driver latency.`, name: "Network throttling off", category: "Network", summary: "Removes the multimedia packet cap", risk: "low", status: "applied",
    changes: [{ kind: "registry", target: `${MMCSS}\\NetworkThrottlingIndex`, from: "10", to: "0xFFFFFFFF" }] },
  { id: "dns", name: "Faster DNS (1.1.1.1)", category: "Network", summary: "Faster lookups for web pages and launchers. Only offered if it times faster on this PC; it does not change in-game ping", risk: "low", status: "not-applied",
    changes: [{ kind: "setting", target: "Ethernet > IPv4 DNS servers", from: "Automatic (DHCP)", to: "1.1.1.1, 1.0.0.1" }] },
  { id: "sysmain", advice: `Advice only. A 2026 benchmark found no change on a 16 GB PC and slower app launches on a 4 GB test PC. Only worth a look on a 4 GB PC with a hard drive.`, name: "SysMain on demand", category: "Windows services", summary: "Stops prefetching while a game is running", risk: "medium", status: "not-applied",
    changes: [{ kind: "service", target: "SysMain", from: "Automatic", to: "Manual" }] },
  { id: "dvr", advice: `Advice only until a source is found. No measured effect has been found.`, name: "Xbox Game Bar background recording off", category: "Windows services", summary: "Stops automatic clip capture", risk: "low", status: "applied",
    changes: [{ kind: "registry", target: "HKCU\\System\\GameConfigStore\\GameDVR_Enabled", from: "1", to: "0" }] },
  { id: "game-mode", recommended: true, name: "Game Mode on", category: "Windows services", summary: "Microsoft says Windows favours the game and holds back driver update installs while it runs. The effect varies by game and PC: one older PC Gamer test measured between -4% and +3% across games, so Lathe does not promise any change.", risk: "low", status: "not-applied",
    changes: [{ kind: "registry", target: "HKCU\\Software\\Microsoft\\GameBar\\AutoGameModeEnabled", from: "0", to: "1" }, { kind: "registry", target: "HKCU\\Software\\Microsoft\\GameBar\\AllowAutoGameMode", from: "(not set)", to: "1" }] },
  { id: "windowed-opt", recommended: true, name: "Optimizations for windowed games", category: "GPU / NVIDIA", summary: "Microsoft says this lowers frame latency for DX10/11 games in windowed or borderless mode, and it is needed for Auto HDR. No figures given", risk: "low", status: "not-applied",
    changes: [{ kind: "registry", target: "HKCU\\Software\\Microsoft\\DirectX\\UserGpuPreferences\\DirectXUserGlobalSettings", from: "(not set)", to: "SwapEffectUpgradeEnable=1;" }] },
  { id: "mpo-off", name: "Multiplane overlay off", category: "GPU / NVIDIA", summary: "Fixes flicker or stutter on some driver and monitor combinations. Only use it if you see those; needs a restart", risk: "medium", status: "not-applied",
    changes: [{ kind: "registry", target: "HKLM\\SOFTWARE\\Microsoft\\Windows\\Dwm\\OverlayTestMode", from: "(not set)", to: "5" }] },
  { id: "visual-perf", advice: `Advice only. A look-and-feel choice; no measured gain has been found.`, name: "Visual effects for performance", category: "Visual effects", summary: "Turns off window animations and shadows", risk: "low", status: "not-applied",
    changes: [{ kind: "registry", target: "HKCU\\...\\Explorer\\VisualEffects\\VisualFXSetting", from: "0", to: "2" }] },
  { id: "transparency", advice: `Advice only. A look-and-feel choice; no measured gain has been found.`, name: "Transparency off", category: "Visual effects", summary: "Disables acrylic blur in the taskbar and Start", risk: "low", status: "not-applied",
    changes: [{ kind: "registry", target: "HKCU\\...\\Themes\\Personalize\\EnableTransparency", from: "1", to: "0" }] },
]

const defaultProfile = (): GameProfile => ({
  registry: Object.fromEntries(Object.keys(SESSION_TWEAKS).map((id) => [id, false])),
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

interface ScannedGame { id: string; name: string; store: string; exe: string; installDir: string; lastPlayed: number }
const PROFILES_KEY = "pcopti.profiles"
let scanned: Game[] = []
const loadProfiles = (): Record<string, { profile: GameProfile; active: boolean }> => {
  try { return JSON.parse(localStorage.getItem(PROFILES_KEY) ?? "{}") } catch { return {} }
}
/** Profiles saved before the watcher existed have no registry group; fill it in. */
const withRegistry = (p: GameProfile): GameProfile => ({
  ...p,
  registry: Object.fromEntries(Object.keys(SESSION_TWEAKS).map((id) => [id, p.registry?.[id] ?? false])),
})
/** How many retired tweaks saved profiles had switched on. Nothing is changed in Windows for them. */
const retiredSwitchedOn = (saved: Record<string, { profile: GameProfile }>): number =>
  Object.values(saved).reduce((n, s) => n + RETIRED_SESSION_TWEAKS.filter((id) => s.profile?.registry?.[id]).length, 0)
/**
 * Hands the backend the games whose profile is on, so the game watcher can act without the UI
 * (it keeps them in a file). Unknown ids are dropped; the backend refuses them too.
 */
async function syncWatcher(): Promise<void> {
  const saved = loadProfiles()
  const watched = scanned
    .filter((g) => saved[g.id]?.active && g.exe)
    .map((g) => ({
      id: g.id,
      name: g.name,
      exe: g.exe,
      tweaks: Object.entries(withRegistry(saved[g.id].profile).registry).filter(([id, on]) => on && id in SESSION_TWEAKS).map(([id]) => id),
    }))
  await call("watcher_set_profiles", { games: watched })
}

interface WatcherEvent { kind: "applied" | "reverted" | "failed"; id: string; name: string; message: string }
let watcherListening = false
/** Turns the watcher's events into activity-feed lines. Call once when the app starts. */
export async function startWatcherEvents(): Promise<void> {
  if (!isTauri() || watcherListening) return
  watcherListening = true
  const { listen } = await import("@tauri-apps/api/event")
  await listen<WatcherEvent>("watcher-event", ({ payload: e }) => {
    const who = e.name
    if (e.kind === "applied") emit(`Profile applied: ${who}`, "restore")
    else if (e.kind === "reverted") emit(e.id ? `Profile reverted: ${who}` : "Profile reverted after an unexpected exit", "restore")
    else emit(`Profile problem: ${who}. ${e.message}`, "restore")
  })
}

/** Tells the user what the updater is doing. Call once when the app starts. */
export async function startUpdateEvents(): Promise<void> {
  if (!isTauri()) return
  const { listen } = await import("@tauri-apps/api/event")
  let lastState = ""
  await listen<UpdateStatus>("update-status", ({ payload: u }) => {
    if (u.state === lastState && u.state !== "available") return
    lastState = u.state
    if (u.state === "installing" && u.latest) emit(`Updating Lathe to version ${u.latest}. It restarts by itself`)
    else if (u.state === "available" && u.latest) emit(u.message || `Update available: version ${u.latest}`)
  })
}

const resetDone = new Set<string>()
const restorePoints: RestorePoint[] = ([
  { id: "rp4", created: "2026-12-18 02:10:44", description: "Lathe: before 3 changes", type: "Before change", sizeMb: 412 },
  { id: "rp3", created: "2026-12-17 03:17:02", description: "Lathe daily", type: "Daily", sizeMb: 388 },
  { id: "rp2", created: "2026-12-17 21:58:19", description: "Lathe: before Optimize everything", type: "Before change", sizeMb: 1204 },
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

let scanState: ScanReport | null = null
const leftAlone: string[] = []
const logChange = (kind: Change["kind"], target: string, from: string, to: string) =>
  log.unshift({ id: `l${Date.now()}${Math.random()}`, time: stamp(new Date()), area: kind, target, from, to, reverted: false })

let settings: Settings = { startWithWindows: false, restorePointFirst: true, refreshMs: savedRefreshMs(), tempUnit: getTempUnit(), gameWatcher: true, autoUpdate: false }
/** Browser preview only: the real key lives in Windows Credential Manager and never reaches the UI. */
let mockKeySaved = false

const health: HealthFinding[] = [
  { id: "refresh", area: "Display", check: "Refresh rate", severity: "problem", detail: "Display 1 runs at 60 Hz but supports 165 Hz at 2560x1440.", fix: "Switch the display to 165 Hz.", fixKind: "auto",
    changes: [{ kind: "setting", target: "Display 1 > refresh rate", from: "60 Hz", to: "165 Hz" }] },
  { id: "rebar", area: "GPU", check: "Resizable BAR", severity: "warn", detail: "Off (BAR1 is 256 MiB). Some games gain 3-10% with it on.", fix: "In the BIOS turn on Above 4G Decoding and Re-Size BAR Support.", fixKind: "bios" },
  { id: "driver", area: "GPU", check: "GPU driver", severity: "ok", detail: "591.44, released 12 days ago.", fix: "" },
  { id: "expo", area: "Memory", check: "RAM speed", severity: "ok", detail: "DDR5-6000 with EXPO on, dual channel.", fix: "" },
  { id: "chipset", area: "CPU", check: "AMD chipset driver", severity: "ok", detail: "7.06.02.123 installed.", fix: "" },
  { id: "pbo", area: "CPU", check: "Curve Optimizer", severity: "info", detail: "A small negative offset usually runs 5-8 °C cooler at the same speed.", fix: "BIOS > PBO > Curve Optimizer > All cores > Negative 15, then test stability.", fixKind: "bios" },
  { id: "hdd", area: "Storage", check: "Game library drive", severity: "warn", detail: "Your Steam library is on a hard drive. Expect long loads and stutter.", fix: "Move your most-played games to the NVMe drive C:.", fixKind: "manual" },
  { id: "vbs", area: "Windows", check: "Memory Integrity", severity: "info", detail: "Memory Integrity (core isolation) is on. It stops malicious or faulty drivers from loading, which is a security protection. It can cost some game speed. One March 2023 test by Tom's Hardware, on one system, saw about 5% lower at 1080p, about 2% at 4K ultra and about 10% on average in Microsoft Flight Simulator, with little change in many games. Your PC may differ.", fix: "Lathe leaves this alone. It trades some speed for protection, and the numbers are one test, not a promise for your PC." },
  { id: "space", area: "Storage", check: "Free space C:", severity: "ok", detail: "412 GB free (41%).", fix: "" },
  { id: "startup", area: "Windows", check: "Startup programs", severity: "warn", detail: "14 programs start with Windows; 6 don't need to.", fix: "Disable the 6 that don't need to run at sign-in.", fixKind: "auto",
    changes: [
      { kind: "registry", target: "HKCU\\...\\Run\\EpicGamesLauncher", from: "Enabled", to: "Disabled" },
      { kind: "registry", target: "HKCU\\...\\Run\\EADM", from: "Enabled", to: "Disabled" },
      { kind: "registry", target: "HKCU\\...\\Run\\Battle.net", from: "Enabled", to: "Disabled" },
      { kind: "registry", target: "HKLM\\...\\Run\\iCUE", from: "Enabled", to: "Disabled" },
      { kind: "registry", target: "HKLM\\...\\Run\\SignalRgb", from: "Enabled", to: "Disabled" },
      { kind: "registry", target: "HKCU\\...\\Run\\Spotify", from: "Enabled", to: "Disabled" },
    ] },
  { id: "wifi", area: "Network", check: "Connection", severity: "ok", detail: "Wired, 2.5 Gbps. Router 1 ms, internet 14 ms, no loss.", fix: "" },
]

function frameSeries(avgMs: number, spikes: number, n = 600): number[] {
  const out: number[] = []
  let v = avgMs
  for (let i = 0; i < n; i++) {
    v = v + (avgMs - v) * 0.2 + (Math.random() - 0.5) * avgMs * 0.12
    out.push(Math.random() < spikes / n ? avgMs * (2.2 + Math.random() * 1.5) : Math.max(avgMs * 0.7, v))
  }
  return out
}

const benchmarks: BenchmarkRun[] = [
  { id: "b1", game: "Cyberpunk 2077", label: "baseline", when: "2026-12-16 18:30", avgFps: 92.4, low1Fps: 61.8, low01Fps: 44.0, stutters: 23, latencyMs: 38.2, frameTimes: frameSeries(10.8, 23), tweaks: [] },
  { id: "b6", game: "Cyberpunk 2077", label: "baseline", when: "2026-12-16 18:41", avgFps: 91.7, low1Fps: 61.2, low01Fps: 43.5, stutters: 24, latencyMs: 38.5, frameTimes: frameSeries(10.9, 24), tweaks: [] },
  { id: "b2", game: "Cyberpunk 2077", label: "165 Hz + HAGS", when: "2026-12-16 18:52", avgFps: 94.1, low1Fps: 66.5, low01Fps: 50.3, stutters: 15, latencyMs: 35.9, frameTimes: frameSeries(10.6, 15), tweaks: ["hags", "power-plan"] },
  { id: "b7", game: "Cyberpunk 2077", label: "165 Hz + HAGS", when: "2026-12-16 19:03", avgFps: 93.6, low1Fps: 65.9, low01Fps: 49.8, stutters: 16, latencyMs: 36.2, frameTimes: frameSeries(10.7, 16), tweaks: ["hags", "power-plan"] },
  { id: "b3", game: "Cyberpunk 2077", label: "profile on", when: "2026-12-17 22:10", avgFps: 97.8, low1Fps: 72.9, low01Fps: 58.7, stutters: 6, latencyMs: 31.4, frameTimes: frameSeries(10.2, 6), tweaks: ["hags", "power-plan", "nv-latency", "dvr"] },
  { id: "b4", game: "Helldivers 2", label: "baseline", when: "2026-12-09 23:20", avgFps: 118.3, low1Fps: 74.0, low01Fps: 51.2, stutters: 31, latencyMs: 29.8, frameTimes: frameSeries(8.5, 31), tweaks: [] },
  { id: "b5", game: "Helldivers 2", label: "profile on", when: "2026-12-10 00:05", avgFps: 121.0, low1Fps: 83.6, low01Fps: 63.9, stutters: 12, latencyMs: 27.2, frameTimes: frameSeries(8.3, 12), tweaks: ["hags", "power-plan", "nv-latency"] },
]

// ---------------------------------------------------------------- fans (sample)

const mockFan: { status: FanStatus; timer?: number } = {
  status: { admin: true, library: false, pawnIO: false, testRunning: false, progress: "", error: "", service: { installed: false, running: false, cpu: null, gpu: null, fans: [] }, plan: null },
}
const mockFanCurve = (target: number, floor: number, loadDuty: number, limit: number, start: number) => {
  const safeTarget = Math.round(Math.max(0, Math.min(target, limit - 6)))
  const midTemp = safeTarget - 15
  return [
    { tempC: Math.min(start, midTemp - 1), duty: floor },
    { tempC: midTemp, duty: Math.round(floor + (loadDuty - floor) / 2) },
    { tempC: safeTarget, duty: loadDuty },
    { tempC: limit - 5, duty: 100 },
  ]
}
const mockPlan = (o: FanTestOptions): FanPlan => ({
  when: stamp(new Date()), load: o.load === "game" ? "Game" : o.load === "gpu" ? "Gpu" : "Cpu",
  targets: { cpu: o.cpuTarget, gpu: o.gpuTarget, cpuLimit: 92, gpuLimit: 85 },
  predictedCpu: Math.max(55, Math.min(89, o.cpuTarget - 2)), predictedGpu: Math.max(45, Math.min(82, o.gpuTarget - 3)),
  fans: [
    { fan: "Motherboard / Chassis Fan #1", role: "Mostly cools the CPU", floor: 30, loadDuty: 62, cpuEffect: "6.1 C", gpuEffect: "1.2 C", follow: "CPU", curve: mockFanCurve(o.cpuTarget, 30, 62, 92, 50) },
    { fan: "Motherboard / Chassis Fan #2", role: "Mostly cools the GPU", floor: 30, loadDuty: 48, cpuEffect: "1.0 C", gpuEffect: "4.4 C", follow: "GPU", curve: mockFanCurve(o.gpuTarget, 30, 48, 85, 45) },
    { fan: "Motherboard / Chassis Fan #3", role: "Barely affects temperatures: keep it quiet", floor: 25, loadDuty: 30, cpuEffect: "0.2 C", gpuEffect: "0.1 C", follow: "CPU", curve: mockFanCurve(o.cpuTarget, 25, 30, 92, 50) },
    { fan: "Motherboard / Pump", role: "Left alone (pump or not measurable)", floor: null, loadDuty: 100, cpuEffect: "", gpuEffect: "", follow: "", curve: [] },
  ],
})

// ---------------------------------------------------------------- activity

let activity: Activity | null = null
const activityListeners = new Set<(a: Activity | null) => void>()
function emit(text: string, link?: Activity["link"]) {
  activity = { time: stamp(new Date()).slice(11), text, link }
  activityListeners.forEach((l) => l(activity))
}
export function onActivity(cb: (a: Activity | null) => void): () => void {
  activityListeners.add(cb)
  cb(activity)
  return () => { activityListeners.delete(cb) }
}

// ---------------------------------------------------------------- telemetry

let last = { t: Date.now(), cpuTemp: 62, cpuLoad: 38, cpuClock: 4950, gpuTemp: 58, gpuLoad: 71, gpuClock: 1905, ramUsedGb: 14.2, gpuPowerW: 210 }
const walk = (v: number, step: number, lo: number, hi: number) => clamp(v + (Math.random() - 0.5) * step, lo, hi)

function nextSample(): Telemetry & { [K in keyof Telemetry]: number } {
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
    gpuPowerW: Math.round(clamp(60 + gpuLoad * 2.3 + (Math.random() - 0.5) * 10, 40, 320)),
  }
  return last
}

/** Seeds 60 s of history so the graph is full on first paint. */
export function getTelemetryHistory(seconds = 60): Telemetry[] {
  if (isTauri()) return [] // real samples only, no made-up history
  const out: Telemetry[] = []
  for (let i = 0; i < seconds; i++) out.push({ ...nextSample(), t: Date.now() - (seconds - i) * 1000 })
  return out
}

export function subscribeTelemetry(cb: (s: Telemetry) => void, intervalMs = settings.refreshMs): () => void {
  if (isTauri()) {
    const id = setInterval(async () => {
      // A hidden window asks for nothing, which lets the sensor reader sleep until it is shown again.
      if (document.hidden) return
      try {
        const s = await call<Omit<Telemetry, "t"> | null>("get_telemetry")
        if (s) cb({ ...s, t: Date.now() })
      } catch { /* sensor reader unavailable; keep the last value */ }
    }, intervalMs)
    return () => clearInterval(id)
  }
  const id = setInterval(() => cb(nextSample()), intervalMs)
  return () => clearInterval(id)
}

// ---------------------------------------------------------------- calls

export type ConflictAction = "fans" | "gameFiles"

export const api = {
  async getSystemInfo(): Promise<SystemInfo> {
    if (isTauri()) return call<SystemInfo>("get_system_info")
    return { ...system }
  },
  async getScore(): Promise<SystemScore> {
    if (isTauri()) {
      const found = await call<HealthFinding[]>("get_health")
      const real = await api.getTweaks()
      const rec = real.filter((t) => t.recommended && t.status !== "unavailable")
      const penalty = (f: HealthFinding) => (f.severity === "problem" ? 1 : f.severity === "warn" ? 0.5 : 0)
      const factors: ScoreFactor[] = found.map((f) => ({ label: f.check, points: Math.round(10 * (1 - penalty(f))), max: 10, findingId: f.id }))
      if (rec.length) factors.push({ label: "Recommended tweaks", points: Math.round((rec.filter((t) => t.status === "applied").length / rec.length) * 20), max: 20 })
      const max = factors.reduce((a, f) => a + f.max, 0)
      const score = Math.round((factors.reduce((a, f) => a + f.points, 0) / max) * 100)
      const worst = factors.filter((f) => f.points < f.max).sort((a, b) => (b.max - b.points) - (a.max - a.points))[0]
      return { score, factors, reason: worst ? `Biggest gain: ${worst.label.toLowerCase()} (+${worst.max - worst.points}).` : "Nothing left to fix." }
    }
    const factors: ScoreFactor[] = [
      { label: "Refresh rate", points: health.find((h) => h.id === "refresh")!.severity === "ok" ? 20 : 0, max: 20, findingId: "refresh" },
      { label: "Memory speed", points: 20, max: 20 },
      { label: "Drivers", points: 15, max: 15 },
      { label: "Resizable BAR", points: 0, max: 10, findingId: "rebar" },
      { label: "Game storage", points: 5, max: 10, findingId: "hdd" },
      { label: "Background load", points: health.find((h) => h.id === "startup")!.severity === "ok" ? 10 : 6, max: 10, findingId: "startup" },
      { label: "Recommended tweaks", points: Math.round((tweaks.filter((t) => t.recommended && t.status === "applied").length / tweaks.filter((t) => t.recommended).length) * 15), max: 15 },
    ]
    const score = factors.reduce((a, f) => a + f.points, 0)
    const worst = factors.filter((f) => f.points < f.max).sort((a, b) => (b.max - b.points) - (a.max - a.points))[0]
    return { score, factors, reason: worst ? `Biggest gain: ${worst.label.toLowerCase()} (+${worst.max - worst.points}).` : "Nothing left to fix." }
  },
  async getHealth(): Promise<HealthFinding[]> {
    if (isTauri()) return call<HealthFinding[]>("get_health")
    await wait(250); return health.map((h) => ({ ...h })) },
  async fixFinding(id: string, opts: ApplyOptions & { quiet?: boolean }): Promise<void> {
    if (isTauri()) return // no real finding is auto-fixable yet
    const f = health.find((h) => h.id === id)
    if (!f || f.fixKind !== "auto") return
    const total = (f.changes?.length ?? 0) + (opts.createRestorePoint ? 1 : 0)
    let done = 0
    if (opts.createRestorePoint) { opts.onProgress?.(0, total, "Creating restore point"); await wait(600); done++ }
    for (const c of f.changes ?? []) {
      opts.onProgress?.(done, total, c.target); await wait(200)
      log.unshift({ id: `l${Date.now()}${Math.random()}`, time: stamp(new Date()), area: c.kind, target: c.target, from: c.from, to: c.to, reverted: false })
      done++
    }
    f.severity = "ok"
    f.detail = f.id === "refresh" ? "Display 1 runs at 165 Hz, its highest refresh rate." : "6 startup programs disabled; 8 remain."
    f.fix = ""
    if (!opts.quiet) emit(`Fixed: ${f.check}`, "restore")
  },
  /** The saved "Automatic fixes" choice. In the desktop app it lives in the backend, which applies fixes by it. */
  async getScanLevel(): Promise<AutoFixLevel> {
    if (isTauri()) return call<AutoFixLevel>("scan_get_level")
    return getAutoFixLevel()
  },
  async setScanLevel(l: AutoFixLevel): Promise<void> {
    if (isTauri()) return call("scan_set_level", { level: l })
    setAutoFixLevel(l)
  },
  /** The full scan is a sample in the browser; in the desktop app it is a real, read-only preview. */
  scanAvailable(): boolean { return true },
  async runScan(o: ScanOptions, hooks: ScanHooks): Promise<ScanReport> {
    if (isTauri()) return runRealScan(o, hooks)
    const scenario = scenarioParam() as Scenario
    const names = stepNames(o)
    let claude = o.ai ? (scenario === "nokey" ? "nokey" : scenario === "failed" ? "failed" : "ok") : "off"
    for (const [i, label] of names.entries()) {
      if (hooks.signal?.aborted) throw new DOMException("Scan cancelled", "AbortError")
      hooks.onStep(i, names.length, label)
      if (label === "Claude" && claude === "ok" && !(await hooks.confirmSend(sampleReport(o, scenario).sentText))) claude = "off"
      await wait(label === "Claude" ? 400 : 750)
    }
    if (hooks.signal?.aborted) throw new DOMException("Scan cancelled", "AbortError")
    scanState = sampleReport(o, scenario)
    scanState.claude = claude as ScanReport["claude"]
    if (o.level === "auto" || o.level === "tell") {
      const waiting = scanState.gameRunning
      for (const f of scanState.findings) {
        if (f.handling !== "auto") continue
        if (waiting) { f.state = "waiting"; continue }
        if (scenario === "putback" && f.id === "dump") { f.state = "put-back"; continue }
        f.state = "fixed-auto"
        for (const c of f.changes) logChange(c.kind, c.target, c.from, c.to)
      }
    }
    return structuredClone(scanState)
  },
  async applyScanFixes(ids: string[], opts: ApplyOptions): Promise<ScanReport> {
    if (isTauri()) {
      // The restore point is always made by the app; the option only matters in the browser sample.
      const done = await invokeText<ApplyDone>("scan_apply_fixes", { ids })
      const n = done.results.filter((x) => x.state === "fixed").length
      if (n > 0) emit(`Applied ${n} ${n === 1 ? "fix" : "fixes"}`, "restore")
      return mergeFixResults(done)
    }
    if (!scanState) throw new Error("No scan to apply.")
    const list = scanState.findings.filter((f) => ids.includes(f.id) && f.state !== "fixed" && f.state !== "fixed-auto")
    const total = list.length + (opts.createRestorePoint ? 1 : 0)
    let done = 0
    if (opts.createRestorePoint) { opts.onProgress?.(0, total, "Creating restore point"); await wait(600); done++ }
    for (const f of list) {
      opts.onProgress?.(done, total, f.title); await wait(300)
      for (const c of f.changes) logChange(c.kind, c.target, c.from, c.to)
      f.state = "fixed"; done++
    }
    emit(`Applied ${list.length} ${list.length === 1 ? "fix" : "fixes"}`, "restore")
    return structuredClone(scanState)
  },
  /** Undo one fix. Undoing an automatic one also puts it on the list Lathe leaves alone. */
  async undoScanFix(id: string): Promise<ScanReport> {
    if (isTauri()) {
      await invokeText<number>("scan_undo_fix", { id })
      if (!realReport) throw new Error("No scan to undo.")
      const f = realReport.findings.find((x) => x.id === id)
      if (f) {
        const wasAuto = f.state === "fixed-auto"
        f.state = "open"
        f.handling = "ask"
        emit(wasAuto ? "Undone. Lathe won't fix this by itself again." : "Undone", "restore")
      }
      return structuredClone(realReport)
    }
    if (!scanState) throw new Error("No scan to undo.")
    const f = scanState.findings.find((x) => x.id === id)
    if (f && (f.state === "fixed" || f.state === "fixed-auto")) {
      if (f.state === "fixed-auto" && !leftAlone.includes(f.id)) leftAlone.push(f.id)
      for (const c of f.changes) logChange(c.kind, c.target, c.to, c.from)
      f.state = "open"
      f.handling = "ask"
    }
    await wait(250)
    emit(f?.handling === "ask" ? "Undone" : "Undone. Lathe won't fix this by itself again.", "restore")
    return structuredClone(scanState)
  },
  /** Mock only: the game closed, so the waiting fixes apply. */
  async resumeScanFixes(): Promise<ScanReport> {
    if (isTauri()) {
      // The game closed: apply what was waiting.
      const ids = (realReport?.findings ?? []).filter((f) => f.state === "waiting").map((f) => f.id)
      return mergeFixResults(await invokeText<ApplyDone>("scan_apply_fixes", { ids }))
    }
    if (!scanState) throw new Error("No scan.")
    scanState.gameRunning = false
    for (const f of scanState.findings) if (f.state === "waiting") { f.state = "fixed-auto"; for (const c of f.changes) logChange(c.kind, c.target, c.from, c.to) }
    return structuredClone(scanState)
  },
  async getLeftAlone(): Promise<{ id: string; title: string }[]> {
    if (isTauri()) return call<{ id: string; title: string }[]>("scan_left_alone")
    return leftAlone.map((id) => ({ id, title: sampleReport({ symptoms: [], since: "", note: "", deep: false, ai: false, level: "off" }).findings.find((f) => f.id === id)?.title ?? id }))
  },
  /** Benchmark runs. The desktop app has no capture yet, so it has no runs; it never shows the browser's samples. */
  async getBenchmarks(): Promise<BenchmarkRun[]> { return isTauri() ? [] : benchmarks.map((b) => ({ ...b })) },
  /** Whether runs can really be recorded. False in the desktop app until frame capture exists. */
  canRecordBenchmark(): boolean { return !isTauri() },
  async recordBenchmark(game: string, label: string, seconds: number, onProgress?: (s: number) => void): Promise<BenchmarkRun> {
    if (isTauri()) throw new Error("Recording runs is not available yet: Lathe does not capture frames in this version.")
    for (let i = 1; i <= seconds; i++) { await wait(60); onProgress?.(i) }
    const base = benchmarks.filter((b) => b.game === game).slice(-1)[0]
    const avg = (base?.avgFps ?? 100) * (1 + (Math.random() - 0.3) * 0.04)
    const run: BenchmarkRun = {
      id: `b${Date.now()}`, game, label, when: stamp(new Date()).slice(0, 16),
      avgFps: +avg.toFixed(1), low1Fps: +(avg * 0.74).toFixed(1), low01Fps: +(avg * 0.6).toFixed(1),
      stutters: Math.round(Math.random() * 10), latencyMs: +(30 + Math.random() * 4).toFixed(1),
      frameTimes: frameSeries(1000 / avg, 8), tweaks: tweaks.filter((t) => t.status === "applied").map((t) => t.id),
    }
    benchmarks.push(run)
    emit(`Recorded ${game} · ${label}: ${run.avgFps} FPS average`, "benchmarks")
    return run
  },
  /** Values that hold a tweak's setting although Lathe has no log entry for it. A build without the command reports none. */
  async getUnloggedTweak(id: string): Promise<UnloggedValue[]> {
    if (isTauri()) return call<UnloggedValue[]>("get_unlogged_tweak", { id })
    return (sampleUnlogged[id] ?? []).filter(() => !resetDone.has(id)).map((v) => ({ ...v }))
  },
  /** Puts the unlogged values that have a known Windows default back to it. Logged, so it can be undone. */
  async resetTweakToDefault(id: string): Promise<number> {
    if (isTauri()) { const n = await call<number>("reset_tweak_to_default", { id }); emit(`Reset to the Windows default: ${id}`, "restore"); return n }
    await wait(300)
    resetDone.add(id)
    const t = tweaks.find((x) => x.id === id)
    if (t) t.status = "not-applied"
    return (sampleUnlogged[id] ?? []).filter((v) => v.default !== null).length
  },
  async revertTweak(id: string): Promise<void> {
    if (isTauri()) {
      await call("revert_registry_tweak", { id })
      emit(`Reverted: ${id}`, "restore")
      return
    }
    const t = tweaks.find((x) => x.id === id)
    if (!t) return
    await wait(300)
    t.status = "not-applied"
    for (const c of t.changes) log.unshift({ id: `l${Date.now()}${Math.random()}`, time: stamp(new Date()), area: c.kind, target: c.target, from: c.to, to: c.from, reverted: false })
    emit(`Reverted: ${t.name}`, "restore")
  },
  async getAppVersion(): Promise<string> {
    if (isTauri()) {
      const { invoke } = await import("@tauri-apps/api/core")
      return invoke<string>("app_version")
    }
    return "0.6.0"
  },
  async getTweaks(): Promise<Tweak[]> {
    if (!isTauri()) return tweaks.map((t) => ({ ...t }))
    const real = await call<RealTweak[]>("get_registry_tweaks")
    return tweaks.map((t) => {
      const r = real.find((x) => x.id === t.id)
      if (!r) return { ...t, status: "unavailable" as const, unavailableReason: "Coming in a later version." }
      return { ...t, status: r.status, unavailableReason: undefined, changes: r.changes }
    })
  },

  async applyTweaks(ids: string[], opts: ApplyOptions): Promise<void> {
    if (isTauri()) {
      const todo = (await api.getTweaks()).filter((t) => ids.includes(t.id) && t.status === "not-applied")
      const total = todo.length + (opts.createRestorePoint ? 1 : 0)
      if (opts.createRestorePoint) {
        opts.onProgress?.(0, total, "Creating restore point")
        // The Rust side labels a restore point "Before change" by this prefix, so it keeps the old name for now.
        // If it cannot be made, this throws a plain sentence saying nothing was changed and what to do.
        await call("create_restore_point_before_changes", { description: `PC-Opti: before ${todo.length} changes` })
      }
      opts.onProgress?.(opts.createRestorePoint ? 1 : 0, total, "Applying")
      await call("apply_registry_tweaks", { ids: todo.map((t) => t.id) })
      opts.onProgress?.(total, total, "Done")
      emit(`Applied ${todo.length} ${todo.length === 1 ? "optimization" : "optimizations"}${opts.createRestorePoint ? " after a restore point" : ""}`, "restore")
      return
    }
    const todo = tweaks.filter((t) => ids.includes(t.id) && t.status !== "unavailable")
    const total = todo.length + (opts.createRestorePoint ? 1 : 0)
    let done = 0
    if (opts.createRestorePoint) {
      opts.onProgress?.(done, total, "Creating restore point")
      await wait(700)
      restorePoints.unshift({ id: `rp${Date.now()}`, created: stamp(new Date()), description: `Lathe: before ${todo.length} changes`, type: "Before change", sizeMb: 400 })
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
    emit(`Applied ${todo.length} ${todo.length === 1 ? "optimization" : "optimizations"}${opts.createRestorePoint ? " after a restore point" : ""}`, "restore")
  },

  /** Installed games. In the app this scans the PC's drives; in the browser preview it is sample data. */
  async getGames(): Promise<Game[]> {
    if (isTauri()) {
      const found = await call<ScannedGame[]>("scan_games")
      const saved = loadProfiles()
      const retired = retiredSwitchedOn(saved)
      if (retired > 0) {
        for (const g of Object.values(saved)) for (const id of RETIRED_SESSION_TWEAKS) if (g.profile?.registry) delete g.profile.registry[id]
        localStorage.setItem(PROFILES_KEY, JSON.stringify(saved))
        emit(`Removed ${retired} Windows ${retired === 1 ? "setting" : "settings"} from your game profiles: ${retired === 1 ? "it is" : "they are"} advice only now. Nothing was changed in Windows.`)
      }
      scanned = found.map((f) => ({
        id: f.id,
        name: f.name,
        store: f.store,
        exe: f.exe,
        lastPlayed: f.lastPlayed ? stamp(new Date(f.lastPlayed * 1000)).slice(0, 16) : "",
        profileActive: saved[f.id]?.active ?? false,
        profile: withRegistry(saved[f.id]?.profile ?? defaultProfile()),
      }))
      await syncWatcher().catch(() => {})
      return structuredClone(scanned)
    }
    return games.map((g) => ({ ...g, profile: structuredClone(g.profile) }))
  },
  /** A game's icon as a PNG data URL, or null (browser preview, or no icon in the exe). Loaded per game. */
  async getGameIcon(id: string): Promise<string | null> {
    if (!isTauri()) return null
    return call<string | null>("game_icon", { id }).catch(() => null)
  },
  /** Starts the game through its store (Steam, Epic) or its own exe. The backend looks the game up by id. */
  async launchGame(id: string): Promise<void> {
    if (isTauri()) { await call("launch_game", { id }); return }
    const g = games.find((x) => x.id === id)
    if (g) emit(`Started ${g.name}`)
    await wait(300)
  },
  async saveProfile(id: string, profile: GameProfile, active = true): Promise<void> {
    if (isTauri()) {
      const g = scanned.find((x) => x.id === id)
      const saved = loadProfiles()
      saved[id] = { profile, active }
      localStorage.setItem(PROFILES_KEY, JSON.stringify(saved))
      await syncWatcher()
      if (g) emit(active ? `Saved profile: ${g.name}` : `Profile off: ${g.name}`)
      return
    }
    const g = games.find((x) => x.id === id)
    if (g) { g.profile = structuredClone(profile); g.profileActive = active; emit(active ? `Saved profile: ${g.name}` : `Profile off: ${g.name}`) }
    await wait(150)
  },

  async getRestorePoints(): Promise<RestorePoint[]> {
    if (isTauri()) return call<RestorePoint[]>("get_restore_points")
    return restorePoints.map((r) => ({ ...r })) },
  async createRestorePoint(description = "Manual restore point"): Promise<void> {
    if (isTauri()) { await call("create_restore_point", { description }); emit("Restore point created", "restore"); return }
    await wait(600)
    restorePoints.unshift({ id: `rp${Date.now()}`, created: stamp(new Date()), description, type: "Manual", sizeMb: 380 })
    emit("Restore point created", "restore")
  },
  async restore(id: string): Promise<void> {
    if (isTauri()) { await call("restore_to_point", { id }); return }
    await wait(400)
  },

  /** The change log grouped by action. The browser shows a labelled sample. */
  async getTweakHistory(): Promise<TweakChange[]> { return isTauri() ? call<TweakChange[]>("get_tweak_history") : sampleHistory.map((c) => ({ ...c, values: c.values.map((v) => ({ ...v })) })) },
  async getLog(): Promise<LogEntry[]> {
    if (isTauri()) return call<LogEntry[]>("get_log")
    return log.map((l) => ({ ...l })) },
  /** Runs every collector step once and says what each could read. Reads only. Desktop app only: the browser has no PC to read. */
  async scanSelfTest(): Promise<import("@/components/CollectorCheck").SelfTest> {
    if (!isTauri()) throw new Error("The check reads this PC, so it only runs in the desktop app.")
    return call("scan_self_test")
  },
  /** The fuller scan report as text, `md` (Markdown) or `html`, without names or addresses. Desktop app only; it is built from the last scan. */
  async scanReportText(format: "md" | "html"): Promise<string> {
    if (!isTauri()) throw new Error("The report is built by the desktop app, from a real scan.")
    return call<string>("scan_report_text", { format })
  },
  /** Saves that report into Downloads and returns where. Nothing is uploaded. */
  async scanReportSave(format: "md" | "html"): Promise<string> {
    if (!isTauri()) throw new Error("The report is saved by the desktop app.")
    return call<string>("scan_report_save", { format })
  },
  /** What the first scan reads, for the first-scan page. The browser has no scan, so the page keeps its own text. */
  async getFirstScanPlan(): Promise<FirstScanItem[]> { return isTauri() ? call<FirstScanItem[]>("get_first_scan_plan") : [] },
  /** Programs that start with Windows. The browser shows labelled samples. */
  async getStartupItems(): Promise<StartupList> { return isTauri() ? call<StartupList>("get_startup_items") : structuredClone(startupState) },
  /** Errors Windows keeps logging on several days, from the last scan. The browser shows a labelled sample. */
  async getErrorDigest(): Promise<ErrorDigest> { return isTauri() ? call<ErrorDigest>("get_error_digest") : structuredClone(sampleDigest) },
  /** Startup programs and who signed each file, from the last scan. The browser shows a labelled sample. */
  async getStartupEntries(): Promise<StartupEntries> { return isTauri() ? call<StartupEntries>("get_startup_entries") : structuredClone(sampleStartupEntries) },
  /** Windows' reliability records per day, from the last scan. The browser shows a labelled sample. */
  async getReliabilityTimeline(): Promise<ReliabilityTimeline> { return isTauri() ? call<ReliabilityTimeline>("get_reliability_timeline") : structuredClone(sampleReliability) },
  /** The parts of this PC by model name, from the last scan. The browser shows a labelled sample. */
  async getDeviceInventory(): Promise<DeviceInventory> { return isTauri() ? call<DeviceInventory>("get_device_inventory") : structuredClone(sampleInventory) },
  /** Switches one startup entry on or off without deleting it. Returns false when it was already in that state. */
  async setStartupItem(item: StartupItem, enabled: boolean): Promise<boolean> {
    if (isTauri()) { const changed = await call<boolean>("set_startup_item", { id: item.id, enabled }); if (changed) emit(enabled ? "Startup item switched on" : "Startup item switched off", "restore"); return changed }
    await wait(250)
    const it = startupState.items.find((x) => x.id === item.id)
    if (!it) return false
    it.state = enabled ? "enabled" : "disabled"
    startupState = { ...startupState, running: startupState.items.filter((x) => x.state !== "disabled").length, switchedOff: startupState.items.filter((x) => x.state === "disabled").length }
    emit(enabled ? "Startup item switched on" : "Startup item switched off", "restore")
    return true
  },
  /** "This was wrong" for one finding of the last scan, with a reason. Kept on this PC. Desktop app only. */
  async addScanFeedback(id: string, reason: string): Promise<void> {
    if (!isTauri()) throw new Error("This is recorded by the desktop app, from a real scan.")
    await call<void>("scan_feedback_add", { id, reason })
  },
  async listScanFeedback(): Promise<import("@/components/FeedbackList").FeedbackEntry[]> {
    return isTauri() ? call("scan_feedback_list") : []
  },
  async removeScanFeedback(index: number): Promise<void> {
    if (isTauri()) await call<boolean>("scan_feedback_remove", { index })
  },
  /** The reported findings as redacted JSON text, to read before copying. Nothing is sent. */
  async scanFeedbackText(): Promise<string> {
    if (!isTauri()) throw new Error("This is built by the desktop app.")
    return call<string>("scan_feedback_text")
  },
  /** Your history and the last scan's findings as redacted JSON or CSV text, for a preview. Desktop app only. */
  async dataExportText(format: "json" | "csv"): Promise<string> {
    if (!isTauri()) throw new Error("The export is built by the desktop app, from your own scan history.")
    return call<string>("data_export_text", { format })
  },
  /** Writes that export to a file at a full path the person typed. Never replaces an existing file. Returns the path. */
  async dataExportSave(format: "json" | "csv", path: string): Promise<string> {
    if (!isTauri()) throw new Error("The export is saved by the desktop app.")
    return call<string>("data_export_save", { format, path })
  },
  /** The network quality log: whether it is on, and why not if it cannot run. Desktop app only (null in the browser). */
  async netLogStatus(): Promise<NetStatus | null> { return isTauri() ? call<NetStatus>("netlog_status") : null },
  /** Switches the router and internet checks on or off; the choice is remembered. Desktop app only. */
  async netLogSetEnabled(enabled: boolean): Promise<NetStatus | null> { return isTauri() ? call<NetStatus>("netlog_set_enabled", { enabled }) : null },
  /** Figures and outages for the last 1 to 48 hours. Desktop app only (null in the browser). */
  async netLogSummary(hours: number): Promise<NetSummary | null> { return isTauri() ? call<NetSummary>("netlog_summary", { hours }) : null },
  /** Deletes every recorded check. Desktop app only. */
  async netLogClear(): Promise<void> { if (isTauri()) await call("netlog_clear") },
  /** The redacted support report for the last scan. The browser shows a labelled sample. */
  async getSupportReport(): Promise<string> {
    if (isTauri()) return call<string>("scan_support_report")
    return SAMPLE_SUPPORT_REPORT
  },

  /** Lathe's own log lines at this level or above, newest first. The browser has no log, so it shows nothing. */
  async appLog(minLevel: LogLevel, hours: number | null): Promise<LogLine[]> {
    return isTauri() ? call<LogLine[]>("get_app_log", { minLevel, hours }) : []
  },

  /** The same lines as cleaned text, oldest first, for copying. */
  async copyAppLog(minLevel: LogLevel, hours: number | null): Promise<string> {
    return isTauri() ? call<string>("copy_app_log", { minLevel, hours }) : ""
  },

  async openLogFolder(): Promise<void> {
    if (isTauri()) await call<void>("open_log_folder")
  },

  /** Saves the report text as a file and returns where it went. The desktop app writes it to Downloads; the browser downloads it. */
  async saveSupportReport(text: string): Promise<string> {
    if (isTauri()) return call<string>("save_support_report", { text })
    const url = URL.createObjectURL(new Blob([text], { type: "text/plain" }))
    const a = document.createElement("a")
    a.href = url
    a.download = "lathe-support-report.txt"
    a.click()
    URL.revokeObjectURL(url)
    return "your Downloads folder"
  },
  // "What changed since it was fine?" The browser shows labelled samples; the desktop app only shows what the scan history holds.
  // Alerts: kept only from real scan findings. The browser shows labelled samples.
  async getAlerts(): Promise<AlertsView> { return isTauri() ? call<AlertsView>("get_alerts") : alertsState() },
  async dismissAlert(key: string): Promise<AlertsView> {
    if (isTauri()) return call<AlertsView>("dismiss_alert", { key })
    alertsSample = dropAlert(key)
    return alertsState()
  },
  async snoozeAlert(key: string, hours: number): Promise<AlertsView> {
    if (isTauri()) return call<AlertsView>("snooze_alert", { key, hours })
    alertsSample = dropAlert(key)
    return alertsState()
  },
  async getTimeline(): Promise<TimelineEvent[]> { return isTauri() ? call<TimelineEvent[]>("get_timeline") : sampleTimeline.map((e) => ({ ...e })) },
  async getSinceFine(): Promise<SinceFine | null> {
    if (isTauri()) return call<SinceFine | null>("get_since_fine")
    return fineAt ? { since: fineAt, changes: sampleSinceFine.changes } : null
  },
  async getResetTweaks(): Promise<ResetTweak[]> { return isTauri() ? call<ResetTweak[]>("get_reset_tweaks") : sampleReset.map((r) => ({ ...r })) },
  async getHistorySnapshots(): Promise<ScanPoint[]> {
    if (isTauri()) return call<ScanPoint[]>("get_history_snapshots")
    return sampleScans.map((s) => ({ ...s, fine: s.takenAt === fineAt }))
  },
  async compareScans(a: string, b: string): Promise<Comparison> {
    if (isTauri()) return call<Comparison>("compare_scans", { a, b })
    return sampleComparison(a, b, sampleScans[sampleScans.length - 1].takenAt)
  },
  async markFine(takenAt: string): Promise<void> {
    if (isTauri()) { await call("mark_fine", { takenAt }); return }
    fineAt = takenAt
  },
  async clearFine(): Promise<void> {
    if (isTauri()) { await call("clear_fine"); return }
    fineAt = null
  },
  // Game upgrades: the browser shows labelled samples; the desktop app shows only what its commands return.
  async getGameUpgrades(): Promise<GameUpgrade[]> { return isTauri() ? call<GameUpgrade[]>("get_game_upgrades") : structuredClone(upgradeState) },
  async applyUpgrade(gameId: string, file: string): Promise<void> {
    if (isTauri()) { await call("apply_upgrade", { gameId, file }); emit("Game file replaced"); return }
    await wait(300)
    const g = upgradeState.find((x) => x.gameId === gameId)
    const f = g?.files.find((x) => x.file === file)
    if (!g || !f?.offer) return
    backupState = [{ id: `b${Date.now()}`, gameId: g.gameId, reverted: false, state: "inPlace", gameName: g.name, file, time: new Date().toISOString(), backedUpVersion: f.version, canRestore: true, note: null }, ...backupState.filter((b) => !(b.gameId === g.gameId && b.file === file))]
    f.version = f.offer.newVersion
    f.sha256 = f.offer.newSha256
    f.offer = null
    f.refusal = "This is already the newest copy Lathe can verify."
    emit("Game file replaced")
  },
  async getUpgradeBackups(): Promise<UpgradeBackup[]> { return isTauri() ? call<UpgradeBackup[]>("get_upgrade_backups") : structuredClone(backupState) },
  async restoreUpgrade(id: string): Promise<void> {
    if (isTauri()) { await call("restore_upgrade", { id }); emit("Game file restored"); return }
    await wait(250)
    backupState = backupState.filter((b) => b.id !== id)
    emit("Game file restored")
  },

  // Drive latency: off by default, numbers and times only, nothing leaves the PC. The browser shows labelled samples.
  async getDriveLatencyStatus(): Promise<DriveLatencyStatus> { return isTauri() ? call<DriveLatencyStatus>("drivelat_status") : { ...sampleDriveStatus, enabled: driveLatencyOn } },
  async setDriveLatency(enabled: boolean): Promise<DriveLatencyStatus> {
    if (isTauri()) return call<DriveLatencyStatus>("drivelat_set_enabled", { enabled })
    driveLatencyOn = enabled
    return { enabled, problem: null }
  },
  async getDriveLatency(hours: number): Promise<DriveLatencyView[]> { return isTauri() ? call<DriveLatencyView[]>("drivelat_view", { hours }) : structuredClone(sampleDriveLatency) },
  async clearDriveLatency(): Promise<void> { if (isTauri()) await call("drivelat_clear") },
  // PC speed test: real timings of the processor, memory and disk. The browser shows labelled samples and a pretend run.
  async getSpeedRuns(): Promise<SavedSpeed[]> { return isTauri() ? call<SavedSpeed[]>("bench_list") : structuredClone(speedState) },
  /** Runs a capture (about a minute). `onProgress` hears each stage; pass 0 is the warm-up that is thrown away. */
  async runSpeedTest(label: string, tweaks: string[], onProgress: (p: SpeedProgress) => void): Promise<SavedSpeed> {
    if (isTauri()) {
      const { listen } = await import("@tauri-apps/api/event")
      const off = await listen<SpeedProgress>("bench-progress", (e) => onProgress(e.payload))
      try { return await call<SavedSpeed>("bench_run", { label, tweaks }) } finally { off() }
    }
    speedAbort = false
    const stages = ["processor, one core", "processor, all cores", "memory", "disk"]
    for (let pass = 0; pass <= 5; pass++) for (const stage of stages) {
      if (speedAbort) throw new Error("Stopped. Nothing was saved.")
      onProgress({ pass, passes: 5, stage })
      await wait(60)
    }
    const base = speedState[speedState.length - 1].capture
    const run: SavedSpeed = { id: `s${Date.now()}`, when: stamp(new Date()), label, tweaks, capture: { ...structuredClone(base), label: SPEED_LABEL, notes: [] } }
    speedState = [...speedState, run]
    return run
  },
  /** Stops a running test early. Nothing is saved. */
  async abortSpeedTest(): Promise<void> { if (isTauri()) { await call("bench_abort"); return } speedAbort = true },
  /** Crashes grouped by program for the last scan. The browser shows labelled samples. */
  async getCrashGroups(): Promise<CrashGroup[]> {
    if (isTauri()) return call<CrashGroup[]>("scan_crash_groups")
    return sampleCrashes.map((c) => ({ ...c }))
  },

  // Windows Settings pages Lathe can open (open-only). The UI sends an id; the address lives in the app.
  async getSettingsShortcuts(): Promise<SettingsShortcut[]> { return isTauri() ? call<SettingsShortcut[]>("get_settings_shortcuts") : sampleShortcuts.map((s) => ({ ...s })) },
  async openSettingsPage(id: string): Promise<void> {
    if (isTauri()) { await call("open_settings_page", { id }); return }
    throw new Error("Windows Settings opens only in the desktop app.")
  },
  /** Whether Microsoft still supports this PC's version of Windows, from the last scan. `null` in the browser or when there is nothing to say. */
  async getWindowsSupport(): Promise<SupportCard | null> {
    if (isTauri()) return call<SupportCard | null>("scan_windows_support")
    return null
  },
  /** Crashes and hangs per program per day for the last scan. Desktop only: the browser has no scan, so it is empty. */
  async getCrashTimeline(): Promise<ProblemDay[]> {
    return isTauri() ? call<ProblemDay[]>("scan_crash_timeline") : sampleProblemDays.map((d) => ({ ...d }))
  },

  /** The warning to show before Lathe touches fans or game files because another program controls the same thing, or null. Read-only. Null in the browser: there is no PC to ask. */
  async getConflictWarning(action: ConflictAction): Promise<string | null> {
    if (isTauri()) return call<string | null>("get_conflict_warning", { action })
    return null
  },
  /** Whether Windows is waiting for a restart, and why. Read-only. `null` in the browser: there is no PC to ask. */
  async getPendingRestart(): Promise<PendingRestart | null> {
    if (isTauri()) return call<PendingRestart>("get_pending_restart")
    return null
  },
  /** Ignores one finding of the last scan, with a reason and an optional "YYYY-MM-DD" to look again. Desktop app only. */
  async ignoreFinding(id: string, reason: string, revisitOn: string | null): Promise<void> {
    if (!isTauri()) throw new Error("Ignoring a finding is saved by the desktop app.")
    await call("scan_ignore", { id, reason, revisitOn })
  },
  /** Stops ignoring a finding. Desktop app only. */
  async unignoreFinding(id: string): Promise<void> {
    if (isTauri()) await call("scan_unignore", { id })
  },

  // Save backup. The save-location list is downloaded only when the user clicks; the browser shows labelled samples.
  async getSaveStatus(): Promise<SaveListStatus> { return isTauri() ? call<SaveListStatus>("saves_status") : { ...sampleSaveStatus } },
  async downloadSaveList(): Promise<SaveListStatus> { return isTauri() ? call<SaveListStatus>("saves_download") : { ...sampleSaveStatus } },
  /** One game's readiness rows. Browser preview shows a labelled sample. */
  async getGameReadiness(gameId: string): Promise<GameReadiness> { return isTauri() ? call<GameReadiness>("get_game_readiness", { id: gameId }) : structuredClone(sampleReadiness) },
  /** Each game's size and what kind of drive it is on. Read-only. Browser preview shows one labelled sample game. */
  async getDiskReport(): Promise<DiskReport> { return isTauri() ? call<DiskReport>("get_disk_report") : structuredClone(sampleDiskReport) },
  async getGameSaves(gameId: string): Promise<GameSaves> { return isTauri() ? call<GameSaves>("saves_for_game", { id: gameId }) : structuredClone(savesState) },
  async backupSaves(gameId: string): Promise<SaveBackup> {
    if (isTauri()) { const b = await call<SaveBackup>("saves_backup", { id: gameId }); emit("Saves backed up"); return b }
    await wait(300)
    const b: SaveBackup = { dirName: `b${Date.now()}`, takenAt: stamp(new Date()), kind: "manual", files: 14, bytes: 52_428_800 }
    savesState = { ...savesState, backups: [b, ...savesState.backups] }
    emit("Saves backed up")
    return b
  },
  async restoreSaves(gameId: string, backup: string): Promise<number> {
    if (isTauri()) { const n = await call<number>("saves_restore", { id: gameId, backup }); emit("Saves restored"); return n }
    await wait(300)
    savesState = { ...savesState, backups: [{ dirName: `r${Date.now()}`, takenAt: stamp(new Date()), kind: "before-restore", files: 14, bytes: 52_428_800 }, ...savesState.backups] }
    emit("Saves restored")
    return 14
  },

  // Tool shortcuts: programs the user adds to a game's page (a mod manager, a trainer for single-player). Lathe only launches them.
  async getGameTools(gameId: string): Promise<GameTool[]> { return isTauri() ? call<GameTool[]>("get_game_tools", { gameId }) : structuredClone(toolState.filter((t) => t.gameId === gameId)) },
  async addGameTool(gameId: string, name: string, path: string, args: string): Promise<GameTool> {
    if (isTauri()) return call<GameTool>("add_game_tool", { gameId, name, path, args })
    if (!/^[A-Za-z]:\\.+\.exe$/i.test(path.trim())) throw new Error("Use the full path to a program, like C:\\Tools\\tool.exe.")
    const t: GameTool = { id: `t${Date.now()}`, gameId, name: name.trim(), path: path.trim(), args }
    toolState = [...toolState, t]
    return t
  },
  async updateGameTool(id: string, name: string, path: string, args: string): Promise<GameTool> {
    if (isTauri()) return call<GameTool>("update_game_tool", { id, name, path, args })
    if (!/^[A-Za-z]:\\.+\.exe$/i.test(path.trim())) throw new Error("Use the full path to a program, like C:\\Tools\\tool.exe.")
    const old = toolState.find((t) => t.id === id)
    if (!old) throw new Error("That tool is not on the list.")
    const t: GameTool = { ...old, name: name.trim(), path: path.trim(), args }
    delete t.missing
    toolState = toolState.map((x) => (x.id === id ? t : x))
    return t
  },
  async removeGameTool(id: string): Promise<void> { if (isTauri()) { await call("remove_game_tool", { id }); return } toolState = toolState.filter((t) => t.id !== id) },
  async launchGameTool(gameId: string, id: string): Promise<void> { if (isTauri()) { await call("launch_game_tool", { gameId, id }); return } await wait(200) },

  async revert(id: string): Promise<void> {
    if (isTauri()) { await call("revert_log_entry", { id }); emit("Change reverted", "restore"); return }
    await wait(250)
    log = log.map((l) => (l.id === id ? { ...l, reverted: true } : l))
    emit("Change reverted", "restore")
  },

  async fanStatus(): Promise<FanStatus> {
    if (isTauri()) {
      const s = await call<FanStatus>("fan_status")
      const arr = <T,>(v: T[] | T | null | undefined): T[] => (v == null ? [] : Array.isArray(v) ? v : [v])
      return { ...s, service: { ...s.service, fans: arr(s.service.fans) }, plan: s.plan ? { ...s.plan, fans: arr(s.plan.fans).map((f) => ({ ...f, curve: arr(f.curve) })) } : null }
    }
    return structuredClone(mockFan.status)
  },
  async fanSetup(): Promise<string> {
    if (isTauri()) return call<string>("fan_setup")
    await wait(1200)
    mockFan.status.library = true; mockFan.status.pawnIO = true
    return "Sensor library and PawnIO driver installed."
  },
  async fanStartTest(o: FanTestOptions): Promise<void> {
    if (isTauri()) {
      if (o.load === "gpu") await call("open_stress_window")
      try { return await call("fan_start_test", { load: o.load, cpuTarget: o.cpuTarget, gpuTarget: o.gpuTarget }) }
      catch (e) { if (o.load === "gpu") await call("close_stress_window").catch(() => undefined); throw e }
    }
    const st = mockFan.status
    st.testRunning = true; st.error = ""
    const steps = ["Learning which control drives which fan...", "All fans 100%: CPU 71 C, GPU 63 C (45s)", "All fans 50%: CPU 79 C, GPU 68 C (45s)", "Motherboard / Chassis Fan #1 at 100%: CPU 74 C, GPU 67 C (40s)", "Motherboard / Chassis Fan #2 at 100%: CPU 78 C, GPU 64 C (40s)"]
    let i = 0
    st.progress = steps[0]
    window.clearInterval(mockFan.timer)
    mockFan.timer = window.setInterval(() => {
      i++
      if (i < steps.length) { st.progress = steps[i]; return }
      window.clearInterval(mockFan.timer)
      st.testRunning = false
      st.plan = mockPlan(o)
      st.progress = `Done. Predicted under load: CPU ${st.plan.predictedCpu} C, GPU ${st.plan.predictedGpu} C. Fan curves are now applied automatically.`
      st.service = { installed: true, running: true, cpu: 61, gpu: 57, fans: st.plan.fans.filter((f) => f.curve.length).map((f) => ({ fan: f.fan, duty: f.floor ?? 30 })) }
      emit("Fan test finished; curves applied", "fans")
    }, 1500)
  },
  async openStressWindow(): Promise<void> {
    if (isTauri()) return call("open_stress_window")
    const game = window.open("/stress.html", "_blank")
    if (!game) throw new Error("The browser blocked opening Block City.")
    game.opener = null
  },
  async closeStressWindow(): Promise<void> {
    if (isTauri()) await call("close_stress_window").catch(() => undefined)
  },
  async fanStopTest(): Promise<void> {
    if (isTauri()) return call("fan_stop_test")
    window.clearInterval(mockFan.timer)
    mockFan.status.testRunning = false
    mockFan.status.error = "Stopped by you."
  },
  async fanApply(): Promise<void> {
    if (isTauri()) return call("fan_apply")
    const st = mockFan.status
    if (st.plan) st.service = { installed: true, running: true, cpu: 61, gpu: 57, fans: st.plan.fans.filter((f) => f.curve.length).map((f) => ({ fan: f.fan, duty: f.floor ?? 30 })) }
    emit("Automatic fan control is on", "fans")
  },
  async fanRemove(): Promise<void> {
    if (isTauri()) return call("fan_remove")
    mockFan.status.service = { installed: false, running: false, cpu: null, gpu: null, fans: [] }
    emit("Automatic fan control is off; fans are back on BIOS control", "fans")
  },

  /** Whether a Claude API key is saved. The key itself can never be read back. */
  async getClaudeKeyStatus(): Promise<boolean> {
    return isTauri() ? call<boolean>("claude_key_status") : mockKeySaved
  },
  async saveClaudeKey(key: string): Promise<void> {
    if (isTauri()) await call("claude_key_save", { key })
    else mockKeySaved = key.trim().length > 0
    emit("Claude API key saved")
  },
  async clearClaudeKey(): Promise<void> {
    if (isTauri()) await call("claude_key_clear")
    else mockKeySaved = false
    emit("Claude API key removed")
  },

  async getSelfCheck(): Promise<SelfCheckRow[]> {
    if (isTauri()) return call<SelfCheckRow[]>("get_self_check")
    return sampleSelfCheck.map((r) => ({ ...r }))
  },
  // Read-only facts. A build without one of these commands makes the call fail, and the card is then left out.
  async getFastStartup(): Promise<FastStartupView> { return isTauri() ? call<FastStartupView>("get_fast_startup") : { ...sampleFastStartup } },
  async getPageFile(): Promise<PageFileView> { return isTauri() ? call<PageFileView>("get_page_file") : { ...samplePageFile } },
  async getVram(): Promise<VramView> { return isTauri() ? call<VramView>("get_vram") : { ...sampleVram } },
  /** The cleaned note Lathe left if it crashed last time, or null. Desktop only; nothing is sent anywhere. */
  async crashNotePending(): Promise<string | null> { return isTauri() ? call<string | null>("crash_note_pending") : null },
  async crashNoteDismiss(): Promise<void> { if (isTauri()) await call<void>("crash_note_dismiss") },
  async getRestoreCheck(): Promise<RestoreCheckView> { return isTauri() ? call<RestoreCheckView>("get_restore_check") : { ...sampleRestoreCheck } },
  async getSelfCost(): Promise<SelfCost> {
    if (isTauri()) return call<SelfCost>("get_self_cost")
    return { processes: 4, memoryMb: 212, cpuPercent: 0.4, memoryBudgetMb: 600, cpuBudgetPercent: 2, overBudget: false, sample: true }
  },
  async getSettings(): Promise<Settings> {
    // The game watcher switch lives in the backend, which is what actually obeys it.
    if (isTauri()) {
      const [w, u, a, r] = await Promise.all([call<{ enabled: boolean }>("watcher_status"), call<UpdateStatus>("update_status"), call<{ on: boolean }>("get_start_with_windows"), call<{ restorePointFirst: boolean }>("get_app_settings")])
      settings = { ...settings, gameWatcher: w.enabled, autoUpdate: u.autoInstall, startWithWindows: a.on, restorePointFirst: r.restorePointFirst }
    }
    return { ...settings }
  },
  /**
   * Puts Lathe's own choices back to their defaults: the restore-point box, temperature unit, sensor refresh and
   * animations. It never touches Windows, the startup entry, the game watcher or automatic updates.
   */
  async resetLatheSettings(): Promise<Settings> {
    if (isTauri()) await call("reset_app_settings")
    resetDisplayDefaults()
    setMotionSetting(true)
    settings = { ...settings, restorePointFirst: true, refreshMs: savedRefreshMs(), tempUnit: getTempUnit() }
    if (isTauri()) emit("Lathe's own settings reset to their defaults", "restore")
    return { ...settings }
  },
  async saveSettings(s: Settings): Promise<void> {
    if (isTauri() && s.gameWatcher !== settings.gameWatcher) await call("watcher_set_enabled", { enabled: s.gameWatcher })
    if (isTauri() && s.autoUpdate !== settings.autoUpdate) await call("update_set_auto", { enabled: s.autoUpdate })
    setTempUnit(s.tempUnit)
    const refreshChanged = s.refreshMs !== settings.refreshMs
    saveRefreshMs(s.refreshMs)
    if (isTauri() && s.restorePointFirst !== settings.restorePointFirst) await call("set_restore_point_first", { enabled: s.restorePointFirst })
    // Starting with Windows is one Run entry for this user, written only when switched on and undoable from the change log.
    if (isTauri() && s.startWithWindows !== settings.startWithWindows) emit(await call<string>("set_start_with_windows", { enabled: s.startWithWindows }), "restore")
    settings = { ...s }
    if (refreshChanged) window.dispatchEvent(new Event("pcopti:refresh-changed"))
    await wait(150)
    emit("Settings saved")
  },

  async getUpdateStatus(): Promise<UpdateStatus> {
    if (isTauri()) return call<UpdateStatus>("update_status")
    return { current: "0.6.1", autoInstall: settings.autoUpdate, state: "idle", latest: null, message: "", canInstall: false }
  },
  /** Asks GitHub now. With `install`, installs a newer version even when automatic installing is off. */
  async checkForUpdates(install = false): Promise<UpdateStatus> {
    if (isTauri()) return call<UpdateStatus>("update_check", { install })
    await wait(600)
    return { current: "0.6.1", autoInstall: settings.autoUpdate, state: "upToDate", latest: null, message: "Lathe is up to date", canInstall: false }
  },
  /** Release notes to show now, or null when Lathe was not just updated. */
  async getChangelog(): Promise<ChangelogInfo | null> {
    return isTauri() ? call<ChangelogInfo | null>("update_changelog") : null
  },
  async markChangelogSeen(): Promise<void> {
    if (isTauri()) await call("update_changelog_seen")
  },
  async openReleasePage(tag: string): Promise<void> {
    if (isTauri()) await call("open_release_page", { tag })
    else window.open(`https://github.com/lmeyer1710-web/PC-Opti/releases/tag/${encodeURIComponent(tag)}`, "_blank", "noopener")
  },

  /** Ids of games the watcher sees running right now (always none in the browser preview). */
  async watcherRunning(): Promise<string[]> {
    return isTauri() ? (await call<{ running: string[] }>("watcher_status")).running : []
  },
  /** Calls back whenever the set of running profiled games changes. Returns an unsubscribe. */
  onWatcherRunning(cb: (ids: string[]) => void): () => void {
    if (!isTauri()) return () => {}
    let off: (() => void) | undefined
    let closed = false
    import("@tauri-apps/api/event").then(({ listen }) => listen<string[]>("watcher-running", (e) => cb(e.payload))).then((u) => { if (closed) u(); else off = u })
    return () => { closed = true; off?.() }
  },
}

/** True when a tweak edits the registry or a service and must be confirmed first. */
export const needsConfirmation = (t: Tweak) => t.changes.some((c) => c.kind === "registry" || c.kind === "service")

export interface MonitorMode { width: number; height: number; hz: number }
export interface MonitorView {
  name: string | null; maker: string; year: number; widthCm: number; heightCm: number
  currentWidth: number; currentHeight: number; currentHz: number | null; bestHzHere: number | null
  topModes: MonitorMode[]; refreshRange: [number, number] | null; hdrSupported: boolean; maxNits: number | null
  checksumOk: boolean; hints: string[]
}
export interface MonitorEntry { width: number; height: number; currentHz: number | null; view: MonitorView | null; note: string | null }

/** What each monitor says it can do, next to what Windows runs it at. The browser gets a made-up monitor; the desktop app never does. */
export async function getMonitors(): Promise<MonitorEntry[]> {
  if (isTauri()) return call<MonitorEntry[]>("get_monitors")
  const view: MonitorView = {
    name: "Sample Monitor 27", maker: "SMP", year: 2023, widthCm: 60, heightCm: 34, currentWidth: 2560, currentHeight: 1440, currentHz: 60, bestHzHere: 144,
    topModes: [{ width: 2560, height: 1440, hz: 144 }, { width: 2560, height: 1440, hz: 60 }, { width: 1920, height: 1080, hz: 144 }, { width: 1920, height: 1080, hz: 60 }],
    refreshRange: [48, 144], hdrSupported: true, maxNits: 400, checksumOk: true,
    hints: ["Running at 60 Hz, but the monitor lists up to 144 Hz at this size.", "This monitor lists 144 Hz at 2560x1440. If Windows doesn't offer it, look at the cable, dock or KVM, or the graphics driver."],
  }
  return [{ width: 2560, height: 1440, currentHz: 60, view, note: null }]
}

export type LogLevel = "info" | "warn" | "error"
/** One line of Lathe's own log. `at` is unix seconds. */
export type LogLine = { at: number; level: LogLevel; text: string }

export interface WakeReport { raw: { command: string; text: string }[]; guesses: string[]; notes: string[] }

/** What woke the PC and what could wake it, from powercfg. `ask` lets Windows show its administrator prompt; without it the desktop app only says it needs one. */
export async function getWakeReport(ask: boolean): Promise<WakeReport> {
  if (isTauri()) return call<WakeReport>("get_wake_report", { ask })
  return {
    raw: [
      { command: "powercfg /lastwake", text: "Wake History Count - 1\nWake History [0]\n  Wake Source Count - 1\n  Wake Source [0]\n    Type: Device\n    Instance Path: PCI\\VEN_10EC&DEV_8168\n    Friendly Name: Realtek PCIe GbE Family Controller" },
      { command: "powercfg /devicequery wake_armed", text: "Realtek PCIe GbE Family Controller\nHID-compliant mouse" },
      { command: "powercfg /waketimers", text: "There are no active wake timers in the system." },
      { command: "powercfg /requests", text: "DISPLAY:\nNone." },
    ],
    guesses: ["Possibly: the last wake came from the network adapter (Realtek PCIe GbE Family Controller). A network message can wake it when \"Wake on LAN\" is on: turn that off for the adapter in Device Manager, Power Management, if you don't use it."],
    notes: ["Read in English only: powercfg prints in the language of the PC, so on another language the guesses may be empty. The raw answers are still shown."],
  }
}
