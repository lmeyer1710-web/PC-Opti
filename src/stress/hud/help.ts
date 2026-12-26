// The key hints under the toolbar, one line per game. The game reads the keys itself (main.ts and demo.ts).
export const HELP = {
  city: "WASD move or drive · F get in or out of a car · Q/E or drag to turn the camera · [ ] load level · M auto load · Tab for demolition",
  demolition: "Click to capture the mouse · look with the mouse, WASD to walk, Shift to run, Space to jump · click to put a charge where the cross-hair points (up to 8) · B sets them all off · R reset · Z undo · V orbit view · Esc frees the mouse · Tab for the city",
} as const

/** Shown small and dimmed, so nobody reads the numbers as a benchmark score. */
export const NOT_A_SCORE = "This is a load test, not a score. Keep this window open and visible. Lathe closes it when the test is done."
