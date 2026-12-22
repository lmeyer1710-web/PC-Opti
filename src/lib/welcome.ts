const KEY = "pcopti.welcomed"

/** Whether the first-run welcome has been shown (or skipped) on this PC. */
export const hasWelcomed = () => { try { return window.localStorage.getItem(KEY) === "yes" } catch { return false } }
export const markWelcomed = () => { try { window.localStorage.setItem(KEY, "yes") } catch { /* blocked storage: the dialog still closes, and may show again next time */ } }
