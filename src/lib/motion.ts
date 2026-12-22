import { useSyncExternalStore } from "react"
import { useReducedMotion } from "@mantine/hooks"

// Animations are on unless the person turns them off here or Windows asks for reduced motion.
// The choice is kept in the browser's storage, like the automatic fixes level, so no Rust setting is needed.
const KEY = "pcopti.motion"
const listeners = new Set<() => void>()

const read = (): boolean => {
  try { return window.localStorage.getItem(KEY) !== "off" } catch { return true }
}

export const getMotionSetting = read

export function setMotionSetting(on: boolean) {
  try { window.localStorage.setItem(KEY, on ? "on" : "off") } catch { /* keeps the old value */ }
  listeners.forEach((l) => l())
}

const subscribe = (l: () => void) => { listeners.add(l); return () => { listeners.delete(l) } }

/** True when animations may play: the Settings switch is on and Windows has not asked for reduced motion. */
export function useMotion(): boolean {
  const setting = useSyncExternalStore(subscribe, read, () => true)
  // Read the preference before the first paint, so a person who asked for reduced motion never sees a blank frame.
  const reduced = useReducedMotion(undefined, { getInitialValueInEffect: false })
  return setting && !reduced
}
