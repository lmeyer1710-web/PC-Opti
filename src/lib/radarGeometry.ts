// Where things sit on the radar. Pure functions, so the drawing code stays thin and these can be tested.
// Wi-Fi gives distance (as signal strength) but never direction, so the angle is only a stable way to
// spread the networks around the dial: the same network is always drawn at the same angle.

/** Seconds for one turn of the sweep. */
export const SWEEP_SECONDS = 6

const GOLDEN = 137.508

/** The number in "network-12". Anything else counts as 0. */
export const aliasNumber = (alias: string): number => Number(/(\d+)$/.exec(alias)?.[1] ?? 0)

/** Degrees clockwise from the top, 0 to 360. Neighbouring numbers land far apart. */
export const blipAngle = (alias: string): number => (aliasNumber(alias) * GOLDEN) % 360

/** 0 at the centre (this PC) to 1 at the rim. Strong signal is close: 100% sits near the centre, 0% at the rim. */
export const blipRadius = (signal: number): number => 0.2 + 0.75 * (1 - Math.min(100, Math.max(0, signal)) / 100)

/** Position on a dial of the given radius, centred on (cx, cy). */
export function blipPoint(alias: string, signal: number, cx: number, cy: number, radius: number) {
  const a = (blipAngle(alias) * Math.PI) / 180
  const r = blipRadius(signal) * radius
  return { x: cx + r * Math.sin(a), y: cy - r * Math.cos(a) }
}

/** Degrees the sweep has turned at a time in milliseconds. */
export const sweepAngle = (ms: number): number => ((ms / 1000 / SWEEP_SECONDS) * 360) % 360

/** 1 the moment the sweep passes a blip, fading to near 0 as it comes round again. */
export function afterglow(sweepDeg: number, blipDeg: number): number {
  const since = (((sweepDeg - blipDeg) % 360) + 360) % 360
  return Math.exp(-since / 70)
}

/** A ripple's progress 0 to 1 at a time in milliseconds, for ripple number `k` of `n` evenly spaced ones. */
export const ripplePhase = (ms: number, k: number, n: number, periodMs = 2400): number => (((ms / periodMs) + k / n) % 1 + 1) % 1
