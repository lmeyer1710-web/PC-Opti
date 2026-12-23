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
