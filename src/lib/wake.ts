export interface WakeView { state: "ok" | "needsAdmin" | "unavailable"; points: string[]; lastWake: string; timers: string; note: string | null }

export const sampleWake: WakeView = {
  state: "ok",
  points: ["Possibly: the last wake came from a device (Sample USB keyboard). Moving or pressing it wakes the PC."],
  lastWake: "Wake History Count - 1\\nWake History [0]\\n  Wake Source Count - 1\\n  Wake Source [0]\\n    Type: Device\\n    Instance Path: Sample\\n    Friendly Name: Sample USB keyboard",
  timers: "There are no active wake timers in the current power scheme.",
  note: null,
}
