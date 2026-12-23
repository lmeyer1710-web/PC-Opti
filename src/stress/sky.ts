// The sky over the city and the light it gives, for any moment of a day. 0 is midnight, 0.25 sunrise, 0.5 noon, 0.75
// sunset. Colours are red, green, blue from 0 to 1.

export type Rgb = [number, number, number]

export interface Sky {
  /** Colour at the top of the sky and at the horizon, which is also the fog colour. */
  top: Rgb
  horizon: Rgb
  sunColor: Rgb
  /** Unit vector pointing at the sun, x east, y up, z south. Below the horizon at night. */
  sunDir: [number, number, number]
  sun: number
  /** Brightness of the sky-and-ground light that fills the shadows. */
  hemi: number
  /** 0 by day, 1 at night: how far the windows and lamps are lit. */
  night: number
}

const mix = (a: Rgb, b: Rgb, t: number): Rgb => [a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t]
const smooth = (a: number, b: number, x: number) => { const t = Math.min(1, Math.max(0, (x - a) / (b - a))); return t * t * (3 - 2 * t) }

const DAY_TOP: Rgb = [0.32, 0.55, 0.88], DAY_HORIZON: Rgb = [0.72, 0.84, 0.95]
const DUSK_TOP: Rgb = [0.28, 0.3, 0.5], DUSK_HORIZON: Rgb = [0.98, 0.62, 0.38]
const NIGHT_TOP: Rgb = [0.02, 0.03, 0.08], NIGHT_HORIZON: Rgb = [0.07, 0.09, 0.17]

export function skyAt(time: number): Sky {
  const t = ((time % 1) + 1) % 1
  const angle = (t - 0.25) * Math.PI * 2
  const elev = Math.sin(angle)
  // The sun rises in the east, goes over slightly to the south, and sets in the west.
  const sunDir: [number, number, number] = [Math.cos(angle), elev, 0.35]
  const len = Math.hypot(...sunDir)
  sunDir[0] /= len; sunDir[1] /= len; sunDir[2] /= len

  const day = smooth(-0.05, 0.3, elev)
  const glow = Math.max(0, 1 - Math.abs(elev) / 0.3)
  let top = mix(NIGHT_TOP, DAY_TOP, day)
  let horizon = mix(NIGHT_HORIZON, DAY_HORIZON, day)
  top = mix(top, DUSK_TOP, glow * 0.7)
  horizon = mix(horizon, DUSK_HORIZON, glow * 0.85)
  const sunColor = mix([1, 0.45, 0.2], [1, 0.95, 0.82], smooth(0, 0.5, elev))
  const sun = 2.1 * smooth(-0.02, 0.35, elev)
  return { top, horizon, sunColor, sunDir, sun, hemi: 0.34 + 0.46 * day, night: 1 - smooth(-0.15, 0.05, elev) }
}
