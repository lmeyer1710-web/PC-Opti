// Read-only facts about this PC that Lathe words but never changes: how Shut down behaves, the page file, how full
// the graphics memory is, and whether a restore point exists. The backend words each one; nothing here scores them.
export interface FastStartupView { state: "on" | "off" | "unknown"; message: string; note: string | null }
export interface PageFileEntry { path: string; managed: boolean; initialMb: number | null; maxMb: number | null }
export interface PageFileView {
  ramBytes: number
  commitUsed: number
  commitLimit: number
  commitPercent: number | null
  mode: "systemManaged" | "fixed" | "off" | "unknown"
  files: PageFileEntry[]
  warning: string | null
  notes: string[]
}
export interface VramView { state: "ok" | "close" | "notMeasured"; usedMb: number | null; totalMb: number | null; percent: number | null; note: string }
/** Graphics memory over the last day, for the whole PC. `rising` is a climb, never a verdict, and no program is named. */
export interface VramWatchView { state: "notEnough" | "steady" | "rising"; samples: number; hours: number | null; fromMb: number | null; toMb: number | null; note: string }
export interface RestoreCheckView {
  state: "ready" | "old" | "none" | "unknown"
  newest: string | null
  newestDescription: string | null
  ageDays: number | null
  message: string
  offerCreate: boolean
}

const GB = 1024 ** 3
export const gb = (bytes: number) => `${(bytes / GB).toFixed(1)} GB`

export const modeText: Record<PageFileView["mode"], string> = {
  systemManaged: "Windows manages the size",
  fixed: "Size set by you",
  off: "No page file",
  unknown: "Could not be read",
}

/** Samples for the browser only. The desktop app never shows these. */
export const sampleFastStartup: FastStartupView = {
  state: "on",
  message: "Fast Startup is on, so Shut down is not a full restart. Use Restart after driver changes.",
  note: "Turning it off is your choice in Windows' power settings. Turning hibernation off needs administrator rights and also removes hybrid sleep. Lathe does not change it.",
}
export const samplePageFile: PageFileView = {
  ramBytes: 31.9 * GB,
  commitUsed: 18.2 * GB,
  commitLimit: 44.9 * GB,
  commitPercent: 40.5,
  mode: "systemManaged",
  files: [{ path: "All drives", managed: true, initialMb: null, maxMb: null }],
  warning: null,
  notes: ["Windows chooses the page file size on every drive."],
}
export const sampleVram: VramView = { state: "ok", usedMb: 5120, totalMb: 12288, percent: 42, note: "5.0 of 12.0 GB of graphics memory is in use by all programs together." }
export const sampleVramWatch: VramWatchView = { state: "steady", samples: 96, hours: 8, fromMb: 4980, toMb: 5120, note: "Graphics memory in use did not climb steadily over the last 8 hours (about 4980 MB at the start, about 5120 MB now)." }
export const sampleRestoreCheck: RestoreCheckView = {
  state: "ready",
  newest: "2026-12-18 02:10:00",
  newestDescription: "PC-Opti: before 3 changes",
  ageDays: 4,
  message: "The newest restore point is 4 days old.",
  offerCreate: false,
}
