/** Read-only lists from the last scan: startup programs and Windows' reliability records. (Parts of this PC: see deviceInventory.ts.) */
export interface StartupEntry { name: string; program: string | null; from: string; signature: "embedded" | "none" | "missing" | "unknown" | string; publisher: string | null }
export interface StartupEntries { checked: boolean; entries: StartupEntry[] }
export interface ReliabilityDay { day: string; appFailures: number; windowsFailures: number; other: number }
export interface ReliabilityTimeline { checked: boolean; days: ReliabilityDay[]; truncated: boolean }

/** What the signature column says. "None" is a fact, not a warning: many Windows files are signed in a catalog. */
export const signatureText = (e: StartupEntry): string => {
  if (e.signature === "embedded") return e.publisher ? `Signed by ${e.publisher}` : "Signed"
  if (e.signature === "none") return "No signature in the file"
  if (e.signature === "missing") return "File not found"
  return "Not checked"
}

export const sampleStartupEntries: StartupEntries = {
  checked: true,
  entries: [
    { name: "Steam", program: "steam.exe", from: "HKCU Run", signature: "embedded", publisher: "Valve Corporation" },
    { name: "RtkAudUService", program: "RtkAudUService64.exe", from: "HKLM Run", signature: "embedded", publisher: "Realtek Semiconductor Corp." },
    { name: "MyOverlay", program: "overlay.exe", from: "HKCU Run", signature: "none", publisher: null },
  ],
}
export const sampleReliability: ReliabilityTimeline = {
  checked: true,
  truncated: false,
  days: [
    { day: "2026-12-19", appFailures: 2, windowsFailures: 0, other: 0 },
    { day: "2026-12-21", appFailures: 1, windowsFailures: 1, other: 0 },
  ],
}

/** Errors Windows keeps logging on several days. Counts and dates only; never a verdict. */
export interface RecurringError { log: string; source: string; eventId: number; count: number; days: number; first: string; last: string; text: string; commonNote: string | null }
export interface ErrorDigest { checked: boolean; truncated: boolean; items: RecurringError[]; leftOut: number }

export const sampleDigest: ErrorDigest = {
  checked: true,
  truncated: false,
  leftOut: 2,
  items: [
    { log: "System", source: "Microsoft-Windows-DistributedCOM", eventId: 10016, count: 24, days: 9, first: "2026-12-04", last: "2026-12-22", text: "Logged 24 times on 9 different days.", commonNote: "Microsoft says this event is logged on ordinary Windows PCs and can be ignored." },
    { log: "Application", source: "Contoso Sample Service", eventId: 1001, count: 7, days: 4, first: "2026-12-15", last: "2026-12-21", text: "Logged 7 times on 4 different days.", commonNote: null },
  ],
}

export const sampleProblemDays: import("@/lib/crashes").ProblemDay[] = [
  { day: "2026-12-21", program: "game.exe", isGame: true, crashes: 2, hangs: 0 },
  { day: "2026-12-19", program: "launcher.exe", isGame: false, crashes: 0, hangs: 1 },
]
