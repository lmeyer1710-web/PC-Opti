/** The alerts list, as the desktop app keeps it. Alerts come only from real scan findings with evidence. */
export interface AlertItem {
  key: string
  source: string
  title: string
  text: string
  severity: "problem" | "warn" | string
  /** Unix seconds. */
  firstSeen: number
  snoozedUntil?: number | null
}
export interface PastAlert { alert: AlertItem; how: "dismissed" | "cleared" | string; at: number }
export interface AlertsView { alerts: AlertItem[]; history: PastAlert[]; count: number }

/** The snooze lengths the app accepts, in hours. */
export const SNOOZES: { hours: 1 | 24 | 168; label: string }[] = [
  { hours: 1, label: "For 1 hour" },
  { hours: 24, label: "For 1 day" },
  { hours: 168, label: "For 1 week" },
]

export const severityLabel = (s: string) => (s === "problem" ? "Problem" : "Worth fixing")

/** "Dismissed" or "Went away on its own": what happened to a past alert. */
export const howLabel = (how: string) => (how === "dismissed" ? "Dismissed" : how === "cleared" ? "Gone in a later scan" : how)

/** A unix time as "2026-12-23 02:10", which the app's date style turns into "23 Dec, 02:10". */
export const stamp = (t: number) => new Date(t * 1000).toISOString().slice(0, 16).replace("T", " ")
