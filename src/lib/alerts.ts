export interface AlertItem { key: string; source: string; title: string; text: string; severity: "problem" | "warn" | string; firstSeen: number; facts: string[]; snoozedUntil: number | null }
export interface PastAlert { alert: AlertItem; how: "dismissed" | "cleared" | string; at: number }
export interface AlertsView { alerts: AlertItem[]; history: PastAlert[]; count: number }

/** The snooze lengths the backend accepts, in hours. */
export const SNOOZE_CHOICES: { hours: 1 | 24 | 168; label: string }[] = [
  { hours: 1, label: "For an hour" },
  { hours: 24, label: "For a day" },
  { hours: 168, label: "For a week" },
]

export const sampleAlerts: AlertsView = {
  alerts: [
    { key: "net.wifi-drops", source: "scan", title: "Wi-Fi dropped several times this week", text: "Windows recorded repeated disconnects from the same adapter.", severity: "warn", firstSeen: 1766300000, facts: ["wifi.disconnects"], snoozedUntil: null },
    { key: "disk.system-low", source: "scan", title: "The system drive is nearly full", text: "Less than 10 percent of the system drive is free.", severity: "problem", firstSeen: 1766300000, facts: ["disk.system"], snoozedUntil: null },
  ],
  history: [],
  count: 2,
}
