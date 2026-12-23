// Whether this PC has started a full scan before. The first-scan page shows only until then.
// Kept in the browser's storage, like the animation setting, so no Rust setting is needed.
const KEY = "pcopti.firstScanStarted"

export function hasStartedScan(): boolean {
  try { return window.localStorage.getItem(KEY) === "yes" } catch { return true }
}

export function markScanStarted() {
  try { window.localStorage.setItem(KEY, "yes") } catch { /* shows the page once more, which is harmless */ }
}
