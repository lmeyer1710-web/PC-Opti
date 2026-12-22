/** "What changed since it was fine?": the shapes mirror the camelCase types in crates/pcopti-core/src/history.rs. */
export type EventKind = "windows" | "bios" | "graphics-driver" | "wifi-driver" | "our-change" | "our-revert"

export interface TimelineEvent {
  at: string
  kind: EventKind
  title: string
  detail: string
  tweakId: string | null
  /** Found by comparing two scans, so the exact moment is not known. */
  approximate: boolean
}

export interface SinceFine { since: string; changes: TimelineEvent[] }

/** A setting Lathe changed that no longer holds. */
export interface ResetTweak {
  tweakId: string
  setAt: string
  now: string
  wanted: string
  afterWindowsChange: string | null
}

export interface ScanPoint { takenAt: string; fine: boolean }

export const kindName: Record<EventKind, string> = {
  windows: "Windows",
  bios: "BIOS",
  "graphics-driver": "Graphics driver",
  "wifi-driver": "Wi-Fi driver",
  "our-change": "Lathe change",
  "our-revert": "Lathe put back",
}

const d = (s: string) => new Date(s).toISOString()
/** Sample for the browser only. The desktop app never shows this. */
export const sampleScans: ScanPoint[] = [
  { takenAt: d("2026-12-20T09:00:00Z"), fine: true },
  { takenAt: d("2026-12-18T21:30:00Z"), fine: false },
  { takenAt: d("2026-12-12T18:05:00Z"), fine: false },
]
export const sampleTimeline: TimelineEvent[] = [
  { at: d("2026-12-21T07:40:00Z"), kind: "graphics-driver", title: "Graphics driver updated", detail: "NVIDIA 551.23 to 552.44", tweakId: null, approximate: true },
  { at: d("2026-12-20T22:15:00Z"), kind: "windows", title: "Windows update installed", detail: "KB5034765 (cumulative update)", tweakId: null, approximate: false },
  { at: d("2026-12-19T02:10:00Z"), kind: "our-change", title: "Lathe changed a setting", detail: "Hardware-accelerated GPU scheduling: off to on", tweakId: "hags", approximate: false },
  { at: d("2026-12-18T21:30:00Z"), kind: "wifi-driver", title: "Wi-Fi driver changed", detail: "Intel 22.250 to 23.10", tweakId: null, approximate: true },
  { at: d("2026-12-12T18:05:00Z"), kind: "bios", title: "BIOS updated", detail: "1.2.0 to 1.3.1", tweakId: null, approximate: true },
]
export const sampleSinceFine: SinceFine = { since: sampleScans[0].takenAt, changes: sampleTimeline.slice(0, 2) }
export const sampleReset: ResetTweak[] = [
  { tweakId: "hags", setAt: d("2026-12-19T02:10:00Z"), now: "Off", wanted: "On", afterWindowsChange: "Windows update KB5034765, 20 Dec" },
]
