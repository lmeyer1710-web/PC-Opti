import { useSyncExternalStore } from "react"
import { stressStore, type StressState } from "../state"

/** Fan speed is added when the game can read it; missing or null means "not available", never a made-up number. */
export type HudState = StressState & { fanRpm?: number | null }

export function useStress(): HudState {
  return useSyncExternalStore((l) => stressStore.subscribe(l), () => stressStore.get() as HudState)
}
