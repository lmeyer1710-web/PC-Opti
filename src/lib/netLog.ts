/** The network quality log, as the desktop app returns it (router and internet checks, off until switched on). */
export interface NetStatus {
  enabled: boolean
  /** Why checking is not running although it is switched on (a damaged log file). */
  problem: string | null
  /** The one public address that is checked, so the screen can say it plainly. */
  outsideAddress: string
}

export interface NetStats {
  sent: number
  lost: number
  lossPercent: number
  medianMs: number | null
  p95Ms: number | null
  worstMs: number | null
  jitterMs: number | null
}

export interface NetOutage {
  target: "router" | "internet"
  start: number
  end: number
  probes: number
  otherAnswered: boolean
}

export interface NetSummary {
  router: NetStats
  internet: NetStats
  outages: NetOutage[]
  /** One line per outage, newest first: Unix seconds and the words. */
  notes: [number, string][]
  first: number | null
  last: number | null
}

/** How far back the figures go. The backend accepts 1 to 48 hours. */
export const NET_RANGES = [
  { hours: 1, label: "1 hour" },
  { hours: 6, label: "6 hours" },
  { hours: 24, label: "24 hours" },
  { hours: 48, label: "2 days" },
] as const

const pad = (n: number) => String(n).padStart(2, "0")

/** Unix seconds as the app's local "YYYY-MM-DD HH:MM", for `when`. */
export function localStamp(unix: number): string {
  const d = new Date(unix * 1000)
  return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())} ${pad(d.getHours())}:${pad(d.getMinutes())}`
}

/** "12 ms", or a dash for a figure that could not be worked out. */
export const ms = (v: number | null): string => (v == null ? "n/a" : `${Math.round(v)} ms`)

/** Invented figures for stories and the browser preview. */
export const sampleNetSummary: NetSummary = {
  router: { sent: 2160, lost: 4, lossPercent: 0.2, medianMs: 3, p95Ms: 9, worstMs: 41, jitterMs: 1.8 },
  internet: { sent: 2160, lost: 31, lossPercent: 1.4, medianMs: 14, p95Ms: 38, worstMs: 212, jitterMs: 5.2 },
  outages: [{ target: "internet", start: 1_766_480_000, end: 1_766_480_090, probes: 9, otherAnswered: true }],
  notes: [[1_766_480_000, "The router answered while the internet did not. That points past your router: your provider or the line."]],
  first: 1_766_473_000,
  last: 1_766_494_000,
}

export const sampleNetStatus: NetStatus = { enabled: true, problem: null, outsideAddress: "1.1.1.1" }
