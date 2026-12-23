// A setting can hold a tweak's value without Lathe having put it there (set by hand, by a tool, or by Windows). Lathe has
// no log entry for it, so "Revert" would have nothing to put back. This says so, and offers a reset only where the Windows
// default is known.
export interface UnloggedValue {
  target: string
  /** What it holds now. */
  current: string
  /** What a reset would put there. null when the Windows default is not known: nothing is offered. */
  default: string | null
}

export const unloggedNote = "Lathe didn't set this, so there is nothing to undo."
export const canReset = (v: UnloggedValue[]): boolean => v.some((x) => x.default !== null)
/** Only the values whose default is known are replaced. */
export const resettable = (v: UnloggedValue[]): UnloggedValue[] => v.filter((x) => x.default !== null)

/** Sample for the browser only: one tweak whose setting Lathe did not make. */
export const sampleUnlogged: Record<string, UnloggedValue[]> = {
  hags: [
    { target: "HKLM\\SYSTEM\\CurrentControlSet\\Control\\GraphicsDrivers\\HwSchMode", current: "2", default: "1" },
    { target: "HKLM\\SYSTEM\\CurrentControlSet\\Control\\GraphicsDrivers\\Example", current: "1", default: null },
  ],
}
