const KEY = "pcopti.welcomed"

/** Whether the first-run welcome has been shown (or skipped) on this PC. */
export const hasWelcomed = () => window.localStorage.getItem(KEY) === "yes"
export const markWelcomed = () => window.localStorage.setItem(KEY, "yes")
