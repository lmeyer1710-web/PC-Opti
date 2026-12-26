export type StartupSource = "run-user" | "run-machine" | "run-machine32" | "folder-user" | "folder-common"
export type StartupState = "enabled" | "disabled" | "unknown"

export interface StartupItem {
  id: string
  name: string
  source: StartupSource
  /** The Where column, in plain words. */
  whereText: string
  command: string
  program: string
  state: StartupState
  needsAdmin: boolean
  /** Part of Windows or its security: never offered for switching off. */
  protected: boolean
  /** Task Manager's High, Medium or Low label, or null when Windows doesn't give one that Lathe can read. */
  impact: string | null
}

export interface StartupList { items: StartupItem[]; running: number; switchedOff: number }

/** Sample for the browser only. The desktop app never shows this. */
export const sampleStartup: StartupList = {
  items: [
    { id: "run-user:Discord", name: "Discord", source: "run-user", whereText: "Your sign-in (Run)", command: "\"C:\\Users\\you\\AppData\\Local\\Discord\\Update.exe\" --processStart Discord.exe", program: "C:\\Users\\you\\AppData\\Local\\Discord\\Update.exe", state: "enabled", needsAdmin: false, protected: false, impact: null },
    { id: "run-user:Steam", name: "Steam", source: "run-user", whereText: "Your sign-in (Run)", command: "\"C:\\Program Files (x86)\\Steam\\steam.exe\" -silent", program: "C:\\Program Files (x86)\\Steam\\steam.exe", state: "enabled", needsAdmin: false, protected: false, impact: null },
    { id: "run-machine:RtkAudUService", name: "Realtek HD Audio Manager", source: "run-machine", whereText: "Every user (Run)", command: "C:\\Windows\\System32\\RtkAudUService64.exe -background", program: "C:\\Windows\\System32\\RtkAudUService64.exe", state: "enabled", needsAdmin: true, protected: false, impact: null },
    { id: "run-machine:SecurityHealth", name: "Windows Security notification icon", source: "run-machine", whereText: "Every user (Run)", command: "C:\\Windows\\system32\\SecurityHealthSystray.exe", program: "C:\\Windows\\system32\\SecurityHealthSystray.exe", state: "enabled", needsAdmin: true, protected: true, impact: null },
    { id: "folder-user:OneNote", name: "OneNote", source: "folder-user", whereText: "Your Startup folder", command: "C:\\Users\\you\\AppData\\Roaming\\Microsoft\\Windows\\Start Menu\\Programs\\Startup\\OneNote.lnk", program: "", state: "disabled", needsAdmin: false, protected: false, impact: null },
  ],
  running: 4,
  switchedOff: 1,
}
