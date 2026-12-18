import { useEffect, useState } from "react"
import { getTelemetryHistory, subscribeTelemetry, type Telemetry } from "@/lib/api"

// One shared sensor feed for the whole window (top bar and Overview read the same samples).
let history: Telemetry[] | null = null
const listeners = new Set<(h: Telemetry[]) => void>()
let stop: (() => void) | null = null

function ensureFeed() {
  if (!history) history = getTelemetryHistory(60)
  if (!stop) {
    stop = subscribeTelemetry((s) => {
      history = [...history!.slice(-59), s]
      listeners.forEach((l) => l(history!))
    })
  }
}

export function useTelemetry(): Telemetry[] {
  ensureFeed()
  const [h, setH] = useState<Telemetry[]>(history!)
  useEffect(() => {
    listeners.add(setH)
    return () => { listeners.delete(setH) }
  }, [])
  return h
}
