/** Game crash explainer: the shape mirrors `scan_crash_groups` (camelCase). Games come first, then newest. */
/** One program on one day: crashes and hangs Windows logged. Counts only. */
export interface ProblemDay {
  /** UTC date, YYYY-MM-DD. */
  day: string
  program: string
  isGame: boolean
  crashes: number
  hangs: number
}

export interface CrashGroup {
  program: string
  isGame: boolean
  count: number
  /** ISO times of the first and last crash in the group. */
  first: string
  last: string
  moduleNote: string | null
  exceptionNote: string | null
  /** How many of the crashes had a graphics driver reset within two minutes. */
  driverResets: number
}

/** Sample for the browser only. The desktop app never shows this. */
export const sampleCrashes: CrashGroup[] = [
  {
    program: "Cyberpunk2077.exe", isGame: true, count: 4, first: "2026-12-14T21:12:00Z", last: "2026-12-20T22:40:00Z",
    moduleNote: "It crashed inside nvwgf2umx.dll, the NVIDIA graphics driver, in all 4 crashes.",
    exceptionNote: "The error code was 0xc0000005 (the program touched memory it should not have) each time.",
    driverResets: 3,
  },
  {
    program: "chrome.exe", isGame: false, count: 2, first: "2026-12-19T09:30:00Z", last: "2026-12-19T09:31:00Z",
    moduleNote: null, exceptionNote: "The error code was 0xc0000409 (the program stopped itself after a safety check failed).", driverResets: 0,
  },
]
