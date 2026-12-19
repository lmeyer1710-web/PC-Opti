export type ScreenId = "overview" | "health" | "optimizations" | "benchmarks" | "profiles" | "fans" | "restore" | "settings"

export const go = (id: ScreenId, focus?: string) => {
  window.location.hash = focus ? `#/${id}?focus=${encodeURIComponent(focus)}` : `#/${id}`
}

export const focusParam = () => new URLSearchParams(window.location.hash.split("?")[1] ?? "").get("focus")
