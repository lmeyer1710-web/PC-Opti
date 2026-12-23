// "What is Lathe itself doing on this PC?" Fixed rows of facts, worded by the backend. No score, no verdict.
export interface SelfCheckRow { id: string; label: string; value: string }

/** Sample for the browser only. The desktop app never shows this. */
export const sampleSelfCheck: SelfCheckRow[] = [
  { id: "version", label: "Lathe version", value: "0.9.0" },
  { id: "data", label: "Saved data on this PC", value: "6 files, 1.4 MB." },
  { id: "admin", label: "Administrator rights", value: "Not running as administrator. Some checks and tweaks say so when they need it." },
  { id: "privacy", label: "Microphone and camera", value: "Microphone: used only by Desk sonar, only while you press Start, and a badge shows while it runs. Camera: not used." },
  { id: "fan-service", label: "Fan control helper (optional)", value: "Not installed." },
  { id: "backup", label: "Last backup of Lathe's data", value: "Not available in this version." },
  { id: "update-check", label: "Last update check", value: "2 hours ago." },
]
