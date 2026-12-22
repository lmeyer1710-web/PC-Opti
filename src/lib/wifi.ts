// The Wi-Fi radar's data. In the desktop app it comes from Windows through `radar_sample`; in a browser it is a
// made-up room so the screen can be built and tested. Names and hardware addresses of networks never get here:
// every network is `network-N`.
import { useCallback, useEffect, useRef, useState } from "react"
import { isTauri } from "@/lib/api"

export type Band = "2.4" | "5" | "6"
export type Movement = "learning" | "still" | "moving" | "unavailable"
export type RadarStatus = "ok" | "no-radio" | "needs-location" | "error"

export interface RadarBlip { alias: string; signal: number; band: Band; channel: number }
export interface RadarLink extends RadarBlip { dbm: number }

export interface RadarSnapshot {
  status: RadarStatus
  /** A sentence for the screen when `status` is not "ok". */
  statusNote: string | null
  connected: RadarLink | null
  nearby: RadarBlip[]
  movement: Movement
  /** 0 (as calm as the quiet level) to 1 (well past the movement line). */
  movementLevel: number
  /** Seconds of calibrating left; 0 when done. */
  learnLeft: number
  /** The last 60 seconds, oldest first. */
  movementHistory: Movement[]
  /** 1 (least sensitive) to 5 (most). */
  sensitivity: number
  at: string
}

export const LEARN_SECONDS = 30
const SENSITIVITY_KEY = "pcopti.radar.sensitivity"

export const getSavedSensitivity = (): number => {
  try {
    const n = Number(window.localStorage.getItem(SENSITIVITY_KEY))
    return n >= 1 && n <= 5 ? Math.round(n) : 3
  } catch { return 3 }
}

const call = async <T,>(cmd: string, args?: Record<string, unknown>): Promise<T> => {
  const { invoke } = await import("@tauri-apps/api/core")
  return invoke<T>(cmd, args)
}

// ---- Sample room (browser only) -------------------------------------------------------------------------

const MOCK_NEARBY: RadarBlip[] = [
  { alias: "network-2", signal: 78, band: "5", channel: 36 },
  { alias: "network-3", signal: 62, band: "2.4", channel: 6 },
  { alias: "network-4", signal: 48, band: "2.4", channel: 1 },
  { alias: "network-5", signal: 40, band: "5", channel: 100 },
  { alias: "network-6", signal: 30, band: "2.4", channel: 11 },
  { alias: "network-7", signal: 22, band: "2.4", channel: 6 },
  { alias: "network-8", signal: 14, band: "5", channel: 149 },
]

/** The sample room at second `t` after the screen opened. A person walks past for 9 seconds out of every 45, after learning. */
export function mockSnapshot(t: number, sensitivity: number, scenario = "default"): RadarSnapshot {
  const base = { connected: null, nearby: [], movementHistory: [], movementLevel: 0, learnLeft: 0, sensitivity, at: "" }
  if (scenario === "nolocation") return { ...base, status: "needs-location", statusNote: "Windows only lets apps see nearby networks when location access is on. Turn it on in Windows Settings > Privacy & security > Location, including \"Let desktop apps access your location\". Nothing is shown until then.", movement: "unavailable" }
  if (scenario === "noradio") return { ...base, status: "no-radio", statusNote: "No Wi-Fi adapter was found, or Wi-Fi is turned off.", movement: "unavailable" }
  const learnAt = scenario === "learning" ? -1 : LEARN_SECONDS
  const state = (s: number): Movement => {
    if (scenario === "moving") return s < 4 ? "still" : "moving"
    if (s < learnAt || learnAt < 0) return "learning"
    return (s - learnAt) % 45 >= 30 && (s - learnAt) % 45 < 39 ? "moving" : "still"
  }
  const now = state(t)
  const history = Array.from({ length: Math.min(60, t + 1) }, (_, i) => state(t - Math.min(59, t) + i))
  const wobble = now === "moving" ? 5 * Math.sin(t * 2.1) + 3 * Math.sin(t * 5.3) : 0.6 * Math.sin(t * 1.7)
  const dbm = Math.round(-52 + wobble)
  const tick = (b: RadarBlip, i: number): RadarBlip => ({ ...b, signal: Math.max(2, Math.min(98, Math.round(b.signal + 2 * Math.sin(t / 3 + i)))) })
  return {
    status: "ok", statusNote: null,
    connected: { alias: "network-1", signal: Math.max(0, Math.min(100, 2 * (dbm + 100))), dbm, band: "5", channel: 44 },
    nearby: MOCK_NEARBY.map(tick),
    movement: now,
    movementLevel: now === "moving" ? 0.55 + 0.4 * Math.abs(Math.sin(t * 1.3)) : now === "still" ? 0.08 + 0.05 * Math.abs(Math.sin(t)) : 0,
    movementHistory: history,
    learnLeft: now === "learning" && learnAt > 0 ? Math.max(0, learnAt - t) : now === "learning" ? 12 : 0,
    sensitivity, at: "",
  }
}

// ---- Calls ----------------------------------------------------------------------------------------------

let mockStart = Date.now()

export const radarApi = {
  async sample(scenario = "default"): Promise<RadarSnapshot> {
    if (isTauri()) return call<RadarSnapshot>("radar_sample")
    return mockSnapshot(Math.floor((Date.now() - mockStart) / 1000), getSavedSensitivity(), scenario)
  },
  async calibrate(): Promise<void> {
    if (isTauri()) return call("radar_calibrate")
    mockStart = Date.now()
  },
  async setSensitivity(level: number): Promise<void> {
    try { window.localStorage.setItem(SENSITIVITY_KEY, String(level)) } catch { /* keeps the old value */ }
    if (isTauri()) return call("radar_sensitivity", { level })
  },
}

/**
 * Polls the radar once a second while the screen is open and the window is visible.
 * A hidden window stops asking; the Rust side starts learning again after any gap, so a hidden window is never read as a calm room.
 */
export function useRadar(scenario = "default") {
  const [snap, setSnap] = useState<RadarSnapshot | null>(null)
  const [error, setError] = useState<string | null>(null)
  const alive = useRef(true)
  const look = useCallback(async () => {
    try {
      const s = await radarApi.sample(scenario)
      if (alive.current) { setSnap(s); setError(null) }
    } catch (e) {
      if (alive.current) setError(String(e))
    }
  }, [scenario])
  useEffect(() => {
    alive.current = true
    void radarApi.setSensitivity(getSavedSensitivity()).catch(() => undefined)
    void look()
    const t = window.setInterval(() => { if (!document.hidden) void look() }, 1000)
    return () => { alive.current = false; window.clearInterval(t) }
  }, [look])
  return { snap, error, refresh: look }
}
