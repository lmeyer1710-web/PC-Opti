/** What Lathe changed, grouped by action, as the desktop app returns it. */
export interface ChangedValue {
  /** The undo record. Pass it to the existing undo command to put this one value back. */
  undoRecord: string
  target: string
  from: string
  to: string
  undone: boolean
}

export interface TweakChange {
  tweakId: string
  /** "YYYY-MM-DD HH:MM:SS", local. */
  time: string
  /** "startup" for a startup program or the "Start Lathe with Windows" value, otherwise "registry". */
  kind: "startup" | "registry"
  values: ChangedValue[]
  undone: "none" | "some" | "all"
}

/** "power-throttling" becomes "Power throttling". Used until a tweak has a display name of its own. */
export function tweakLabel(id: string): string {
  const words = id.replace(/[-_.:]+/g, " ").trim()
  return words ? words[0].toUpperCase() + words.slice(1) : "Change"
}

/** Invented changes for stories and the browser preview. */
export const sampleHistory: TweakChange[] = [
  { tweakId: "power-throttling", time: "2026-12-21 22:14:05", kind: "registry", undone: "none", values: [
    { undoRecord: "a1", target: "HKLM\\SYSTEM\\CurrentControlSet\\Control\\Power\\PowerThrottling\\PowerThrottlingOff", from: "not set", to: "1", undone: false },
  ] },
  { tweakId: "startup-entries", time: "2026-12-21 21:40:12", kind: "startup", undone: "some", values: [
    { undoRecord: "b1", target: "Discord", from: "on", to: "off", undone: true },
    { undoRecord: "b2", target: "Steam Client Bootstrapper", from: "on", to: "off", undone: false },
  ] },
  { tweakId: "game-mode", time: "2026-12-19 10:02:44", kind: "registry", undone: "all", values: [
    { undoRecord: "c1", target: "HKCU\\Software\\Microsoft\\GameBar\\AutoGameModeEnabled", from: "0", to: "1", undone: true },
  ] },
]
