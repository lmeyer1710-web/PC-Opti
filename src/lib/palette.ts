// The search behind the Ctrl+K palette: pure functions, no network, no AI. The screen shows the results and
// handles the keys; this file decides what is listed and in what order.
import type { ScreenId } from "@/lib/nav"

export type PaletteTarget =
  | { kind: "screen"; screen: ScreenId }
  | { kind: "game"; gameId: string }
  | { kind: "action"; actionId: string }

export interface PaletteItem {
  /** Unique, stable. */
  id: string
  label: string
  /** A few words shown under the label and also matched. */
  hint: string
  /** Extra words that find it without being shown. */
  keywords?: string[]
  target: PaletteTarget
}

export const SCREENS: { id: ScreenId; label: string; hint: string; keywords: string[] }[] = [
  { id: "overview", label: "Home", hint: "Status and what needs you", keywords: ["overview", "dashboard", "status", "alerts"] },
  { id: "health", label: "Health check", hint: "Scan this PC", keywords: ["scan", "problems", "findings"] },
  { id: "optimizations", label: "Optimizations", hint: "Settings Lathe can change", keywords: ["optimize", "tweaks", "settings"] },
  { id: "benchmarks", label: "Benchmarks", hint: "Measure this PC", keywords: ["test", "speed", "capture"] },
  { id: "fans", label: "Fans", hint: "Fan control and test load", keywords: ["temperature", "cooling", "stress"] },
  { id: "radar", label: "Wi-Fi radar", hint: "Movement near the PC", keywords: ["wifi", "signal"] },
  { id: "sonar", label: "Desk sonar", hint: "Presence by sound", keywords: ["sound", "microphone"] },
  { id: "profiles", label: "Games", hint: "Your games, saves and upgrades", keywords: ["profile", "dlss", "fsr", "xess", "swap", "upgrades", "saves"] },
  { id: "restore", label: "Restore & log", hint: "What changed, and undo", keywords: ["undo", "history", "journal"] },
  { id: "settings", label: "Settings", hint: "Lathe's own settings", keywords: ["preferences", "updates", "key"] },
]

export interface PaletteInput {
  games: { id: string; name: string; store?: string }[]
  actions: { id: string; title: string; does: string }[]
}

/** Everything the palette can jump to: screens, the person's games and the quick actions. */
export function paletteItems(input: PaletteInput): PaletteItem[] {
  const screens: PaletteItem[] = SCREENS.map((s) => ({ id: `screen:${s.id}`, label: s.label, hint: s.hint, keywords: s.keywords, target: { kind: "screen", screen: s.id } }))
  const games: PaletteItem[] = input.games.map((g) => ({ id: `game:${g.id}`, label: g.name, hint: g.store ? `Game, ${g.store}` : "Game", keywords: ["play", "launch"], target: { kind: "game", gameId: g.id } }))
  const actions: PaletteItem[] = input.actions.map((a) => ({ id: `action:${a.id}`, label: a.title, hint: a.does, target: { kind: "action", actionId: a.id } }))
  return [...screens, ...games, ...actions]
}

const norm = (s: string) => s.toLowerCase().normalize("NFKD").replace(/[\u0300-\u036f]/g, "").replace(/[^a-z0-9]+/g, " ").trim()

/** Lower is better; null means it does not match. Every word typed has to match something. */
function score(item: PaletteItem, words: string[]): number | null {
  const label = norm(item.label)
  const labelWords = label.split(" ")
  const rest = norm([item.hint, ...(item.keywords ?? [])].join(" "))
  let total = 0
  for (const w of words) {
    if (label === w) total += 0
    else if (label.startsWith(w)) total += 1
    else if (labelWords.some((x) => x.startsWith(w))) total += 2
    else if (label.includes(w)) total += 4
    else if (rest.split(" ").some((x) => x.startsWith(w))) total += 6
    else if (rest.includes(w)) total += 8
    else return null
  }
  return total
}

const KIND_ORDER = { screen: 0, game: 1, action: 2 } as const

/** The best matches for what was typed. An empty search lists the screens first, in their usual order. */
export function searchPalette(items: PaletteItem[], query: string, limit = 8): PaletteItem[] {
  const words = norm(query).split(" ").filter(Boolean)
  if (words.length === 0) return items.slice(0, limit)
  const scored: { item: PaletteItem; s: number; i: number }[] = []
  items.forEach((item, i) => {
    const s = score(item, words)
    if (s !== null) scored.push({ item, s, i })
  })
  scored.sort((a, b) => a.s - b.s || KIND_ORDER[a.item.target.kind] - KIND_ORDER[b.item.target.kind] || a.i - b.i)
  return scored.slice(0, limit).map((x) => x.item)
}

/** What a screen reader hears for one result, such as "Health check, Scan this PC, screen". */
export function describeResult(item: PaletteItem): string {
  const kind = item.target.kind === "screen" ? "screen" : item.target.kind === "game" ? "game" : "action"
  return `${item.label}, ${item.hint}, ${kind}`
}
