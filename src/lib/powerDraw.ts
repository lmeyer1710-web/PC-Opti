// Power draw of the parts, read from the graphics card. This is NOT wall power: the board, fans, drives and
// the power supply's own losses are not counted, and the processor's watts need a sensor driver Lathe does not install.

export interface PowerSample { gpuPowerW?: number | null }

/** Watts above this are not believed (a bad read, not a real card). */
const MAX_W = 1500

export interface PowerNow {
  /** The newest reading, or null when the card reports none. */
  now: number | null
  /** The average over the samples that had a reading, or null when none did. */
  average: number | null
  /** How many samples had a reading. */
  readings: number
}

export function gpuPower(samples: PowerSample[]): PowerNow {
  const w = samples.map((s) => s.gpuPowerW).filter((v): v is number => typeof v === "number" && Number.isFinite(v) && v >= 0 && v <= MAX_W)
  if (!w.length) return { now: null, average: null, readings: 0 }
  const last = samples[samples.length - 1]?.gpuPowerW
  const now = typeof last === "number" && Number.isFinite(last) && last >= 0 && last <= MAX_W ? last : null
  return { now, average: w.reduce((a, b) => a + b, 0) / w.length, readings: w.length }
}

/** An electricity price per kWh as typed: "0.30" or "0,30". Anything else, a negative or a silly size gives null. */
export function parsePrice(text: string): number | null {
  const t = text.trim().replace(",", ".")
  if (!/^\d+(\.\d{1,4})?$/.test(t)) return null
  const n = Number(t)
  return Number.isFinite(n) && n <= 10 ? n : null
}

/** What these watts cost for one hour at the price per kWh. */
export const costPerHour = (watts: number, pricePerKwh: number): number => (watts / 1000) * pricePerKwh

const KEY = "pcopti.kwhPrice"
export function savedPrice(): string {
  try { const v = window.localStorage.getItem(KEY) ?? ""; return parsePrice(v) === null ? "" : v } catch { return "" }
}
export function savePrice(text: string) {
  try { if (parsePrice(text) === null) window.localStorage.removeItem(KEY); else window.localStorage.setItem(KEY, text.trim()) } catch { /* the price lasts until the window closes */ }
}

export const watts = (w: number): string => `${w < 10 ? w.toFixed(1) : Math.round(w)} W`
export const money = (n: number): string => (n < 0.01 ? "under 0.01" : n.toFixed(2))
