export type ScreenId = "overview" | "health" | "optimizations" | "benchmarks" | "profiles" | "upgrades" | "fans" | "radar" | "sonar" | "mouse" | "monitors" | "pacing" | "wake" | "tempsound" | "vramwatch" | "restore" | "settings" | "help"

export const go = (id: ScreenId, focus?: string) => {
  window.location.hash = focus ? `#/${id}?focus=${encodeURIComponent(focus)}` : `#/${id}`
}

export const focusParam = () => new URLSearchParams(window.location.hash.split("?")[1] ?? "").get("focus")

/** Developer hook for the mock scan: #/health?scenario=healthy|unread|waiting|putback|followup|nokey|failed */
export const scenarioParam = () => new URLSearchParams(window.location.hash.split("?")[1] ?? "").get("scenario") ?? "default"
