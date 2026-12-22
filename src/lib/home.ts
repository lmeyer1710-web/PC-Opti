// What the Home screen says, decided from data the app already has. Plain functions, so they can be tested.
import type { Game, HealthFinding, SystemScore, UpdateStatus } from "@/lib/api"
import type { ScreenId } from "@/lib/nav"

export interface LookItem {
  id: string
  /** Red for a problem, orange for worth fixing. */
  level: "problem" | "warn"
  text: string
  /** The longer line, shown on hover. */
  hint?: string
  action: string
  screen: ScreenId
  focus?: string
}

/** The most that Home lists before sending the rest to Health check. */
export const LOOK_LIMIT = 4

/** Problems first, then an update that is ready, then the rest. Health findings only count when they are not fine. */
export function needsLook(findings: HealthFinding[], update: UpdateStatus | null): LookItem[] {
  const fromFinding = (f: HealthFinding): LookItem => ({ id: f.id, level: f.severity === "problem" ? "problem" : "warn", text: f.check, hint: f.detail, action: "View", screen: "health", focus: f.id })
  const problems = findings.filter((f) => f.severity === "problem").map(fromFinding)
  const warns = findings.filter((f) => f.severity === "warn").map(fromFinding)
  const upd: LookItem[] = update?.state === "available" && update.latest ? [{ id: "update", level: "warn", text: `Update ${update.latest.replace(/^v/, "")} is ready`, action: "View", screen: "settings" }] : []
  return [...problems, ...upd, ...warns]
}

const WORDS = ["No", "One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine", "Ten"]

export interface Status {
  sentence: string
  /** The biggest single gain, when there is one. */
  detail: string | null
  primary: { label: string; screen: ScreenId; focus?: string }
}

/** One sentence about the PC and the one best next action. Never promises frames: points are the app's own score. */
export function homeStatus(items: LookItem[], score: SystemScore | null, checked = true): Status {
  // Nothing was read, so nothing can be called fine: the only honest next step is to check.
  if (!checked) return { sentence: "Nothing has been checked yet.", detail: null, primary: { label: "Run health check", screen: "health" } }
  const things = items.filter((i) => i.id !== "update").length
  const sentence = things === 0 ? "Nothing needs fixing right now." : `${things <= 10 ? WORDS[things] : things} ${things === 1 ? "thing is" : "things are"} worth a look.`
  const worst = score?.factors.filter((f) => f.points < f.max).sort((a, b) => b.max - b.points - (a.max - a.points))[0]
  const detail = worst ? `Biggest gain: ${worst.label.toLowerCase()} (+${worst.max - worst.points})` : null
  const primary = worst
    ? worst.findingId ? { label: "Fix in Health check", screen: "health" as const, focus: worst.findingId } : { label: "Open Optimizations", screen: "optimizations" as const }
    : { label: "Run health check", screen: "health" as const }
  return { sentence, detail, primary }
}

/** The games to show, most recently played first (games with no date last, by name). */
export function recentGames(games: Game[], n = 4): Game[] {
  return [...games].sort((a, b) => (b.lastPlayed || "").localeCompare(a.lastPlayed || "") || a.name.localeCompare(b.name)).slice(0, n)
}
