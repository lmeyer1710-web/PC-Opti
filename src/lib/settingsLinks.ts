// Windows Settings pages Lathe can open. Open-only: Lathe changes nothing on them. The desktop app sends just an id.
export interface SettingsShortcut { id: string; title: string; hint: string }

/** Sample for the browser only. */
export const sampleShortcuts: SettingsShortcut[] = [
  { id: "game-mode", title: "Game Mode", hint: "Windows' own switch for game mode. Lathe does not change it." },
  { id: "graphics", title: "Graphics (per app)", hint: "Choose which graphics card each game uses. Useful on laptops with two." },
  { id: "display", title: "Display and HDR", hint: "Resolution, refresh rate and the HDR switch for each screen." },
  { id: "power", title: "Power and sleep", hint: "Screen and sleep timers, and the power mode." },
  { id: "windows-update", title: "Windows Update", hint: "See pending updates and when the PC will restart." },
  { id: "storage", title: "Storage", hint: "See what is using each drive." },
]
