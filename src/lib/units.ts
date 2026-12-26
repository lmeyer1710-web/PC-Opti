import { useSyncExternalStore } from "react"

// Display preferences that only change how numbers are shown. They are kept in this window's local storage,
// so they survive a restart, and nothing leaves the PC.

export type TempUnit = "C" | "F"
const TEMP_KEY = "pcopti.tempUnit"
const listeners = new Set<() => void>()
const emit = () => listeners.forEach((l) => l())

const read = (key: string): string | null => { try { return window.localStorage.getItem(key) } catch { return null } }
const write = (key: string, v: string) => { try { window.localStorage.setItem(key, v) } catch { /* storage unavailable: the choice lasts until the window closes */ } }

let tempUnit: TempUnit = read(TEMP_KEY) === "F" ? "F" : "C"

export const getTempUnit = (): TempUnit => tempUnit
export function setTempUnit(u: TempUnit) {
  if (u === tempUnit) return
  tempUnit = u
  write(TEMP_KEY, u)
  emit()
}
const subscribe = (cb: () => void) => { listeners.add(cb); return () => { listeners.delete(cb) } }
/** The chosen unit; the component draws again when it changes. */
export const useTempUnit = (): TempUnit => useSyncExternalStore(subscribe, getTempUnit, getTempUnit)

/** A temperature in degrees Celsius, shown in the chosen unit. */
export const toUnit = (c: number, u: TempUnit = tempUnit): number => (u === "F" ? c * 9 / 5 + 32 : c)
export const unitLabel = (u: TempUnit = tempUnit): string => `°${u}`

const REFRESH_KEY = "pcopti.refreshMs"
/** How often the sensors are read, in ms; 250 to 5000, default 1000. */
export function savedRefreshMs(): number {
  const n = Number(read(REFRESH_KEY))
  return Number.isFinite(n) && n >= 250 && n <= 5000 ? Math.round(n) : 1000
}
export function saveRefreshMs(ms: number) { write(REFRESH_KEY, String(ms)) }

/** Back to Celsius and a one second refresh. Only these two display choices; nothing outside Lathe. */
export function resetDisplayDefaults() {
  setTempUnit("C")
  write(REFRESH_KEY, "1000")
}
