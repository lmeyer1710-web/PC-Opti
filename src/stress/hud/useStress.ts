import { useSyncExternalStore } from "react"
import { stressStore, type StressState } from "../state"

/** Readings the game adds when it can read them. Missing or null means "not available", never a made-up number. */
export interface StressSensors { gpuTemp?: number | null; cpuTemp?: number | null; fanRpm?: number | null }
export type HudState = StressState & StressSensors

export function useStress(): HudState {
  return useSyncExternalStore((l) => stressStore.subscribe(l), () => stressStore.get() as HudState)
}
