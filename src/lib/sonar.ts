// Desk sonar: decides from the PC's own microphone whether something near the desk is moving, using an inaudible
// tone from its own speaker. Everything here works on numbers; no audio is stored and none leaves this module.
//
// How it works: the speaker plays a steady tone near 20 kHz. The mic hears that tone straight from the speaker plus
// echoes off the desk, the walls and whoever sits there. Echoes off something still add a constant; echoes off a person
// (breathing, typing, shifting) change a little all the time. Mixing the mic signal down to a slow wave and looking
// at how much it keeps changing, compared with the tone's own strength, says "movement near the desk" or not.
// It is movement sensing, not person detection, and the screen says so.

/** Power of a single frequency in a block, in dB relative to a full-scale sine (so a 0.1 amplitude tone is -20 dB). */
export function goertzelDb(x: ArrayLike<number>, sampleRate: number, hz: number): number {
  const w = (2 * Math.PI * hz) / sampleRate
  const c = 2 * Math.cos(w)
  let s1 = 0, s2 = 0
  for (let i = 0; i < x.length; i++) {
    const s = x[i] + c * s1 - s2
    s2 = s1
    s1 = s
  }
  const power = s1 * s1 + s2 * s2 - c * s1 * s2
  const amp = (2 * Math.sqrt(Math.max(power, 0))) / x.length
  return 20 * Math.log10(Math.max(amp, 1e-9))
}

/** One look every quarter second. */
export interface SonarFrame {
  /** How loud the speaker's tone is at the mic, in dB below full scale. Below about -60 means it cannot be heard. */
  carrierDb: number
  /** How much the echo is changing, as a share of the tone's own strength. 0 in a still room. */
  motion: number
}

/** Baseband rate, and how many baseband samples make one frame (0.25 s). */
const BASE_HZ = 200
const FRAME = 50
/** Time constant, in seconds, with which the still part of the echo is learned and removed. */
const STILL_TAU = 2

/** Mixes the mic signal down to a slow complex wave and measures its wobble. Streaming: any block size works. */
export class SonarFrontEnd {
  private readonly step: number
  private readonly per: number
  private n = 0
  private acc = { i: 0, q: 0, k: 0 }
  private still = { i: 0, q: 0 }
  private primed = false
  private dyn = 0
  private count = 0
  private base = 0
  private mag = 0

  constructor(readonly sampleRate: number, readonly carrierHz: number) {
    this.step = (2 * Math.PI * carrierHz) / sampleRate
    this.per = Math.round(sampleRate / BASE_HZ)
  }

  push(block: ArrayLike<number>): SonarFrame[] {
    const out: SonarFrame[] = []
    const alpha = 1 / (BASE_HZ * STILL_TAU)
    for (let s = 0; s < block.length; s++) {
      const ph = this.step * this.n++
      const x = block[s]
      this.acc.i += x * Math.cos(ph)
      this.acc.q -= x * Math.sin(ph)
      if (++this.acc.k < this.per) continue
      const zi = this.acc.i / this.per, zq = this.acc.q / this.per
      this.acc = { i: 0, q: 0, k: 0 }
      if (!this.primed) { this.still = { i: zi, q: zq }; this.primed = true }
      this.still.i += (zi - this.still.i) * alpha
      this.still.q += (zq - this.still.q) * alpha
      const di = zi - this.still.i, dq = zq - this.still.q
      // Skip the first seconds: the still part is still being learned.
      if (this.base >= BASE_HZ * STILL_TAU) { this.dyn += di * di + dq * dq; this.count++ }
      this.mag += Math.hypot(zi, zq)
      if (++this.base % FRAME === 0) {
        // The tone's strength in this frame itself, so it drops at once when the speaker goes quiet.
        const still = this.mag / FRAME
        this.mag = 0
        const dyn = this.count ? Math.sqrt(this.dyn / this.count) : 0
        this.dyn = 0; this.count = 0
        out.push({ carrierDb: 20 * Math.log10(Math.max(2 * still, 1e-9)), motion: still > 1e-6 ? dyn / still : 0 })
      }
    }
    return out
  }
}

export type PresenceState = "calibrating" | "present" | "away" | "no-signal"

export interface PresenceReading {
  state: PresenceState
  /** The motion share now, smoothed, for a meter. */
  level: number
  /** The line above which it counts as movement. 0 while calibrating. */
  threshold: number
  /** Seconds of calibration left. */
  calibrationLeft: number
}

export interface TrackerOptions {
  /** 1 (least sensitive) to 5. */
  sensitivity?: number
  /** Seconds without movement before "present" turns to "away". */
  awaySeconds?: number
}

const FRAME_SEC = FRAME / BASE_HZ
/** Seconds of an empty room measured to learn what "quiet" looks like. */
export const CALIBRATE_SECONDS = 20
/** Below this the tone is not heard at all, so nothing can be said. */
export const NO_TONE_DB = -60
/** How many times the quiet level counts as movement, for sensitivity 1 to 5. */
const FACTOR = [4, 3, 2.2, 1.7, 1.35]
/**
 * Never react to less than this share of motion, for sensitivity 1 to 5, however quiet the room was. A person's echo
 * moves the signal by a few percent of the tone; a slow drift in volume by about one percent. These are first guesses
 * from synthetic audio and still need a real speaker and mic to tune.
 */
const FLOOR = [0.08, 0.04, 0.02, 0.01, 0.006]
/** A jump in the tone's level (one second against the second before) bigger than this means the volume or the speaker changed, not that someone moved. */
const STEP_DB = 3
/** Frames to ignore after such a jump while the echo settles. */
const SETTLE_FRAMES = 40

const median = (v: number[]) => { const s = [...v].sort((a, b) => a - b); return s.length ? s[Math.floor(s.length / 2)] : 0 }

/** Turns frames into "present", "away", "calibrating" or "no-signal". Never says "away" when it cannot hear the tone. */
export class PresenceTracker {
  private sens: number
  private readonly awayFrames: number
  private mode: "calibrating" | "live" = "calibrating"
  private baseline: number[] = []
  private threshold = 0
  private recent: number[] = []
  private quiet = 0
  private lost = 0
  private present = false
  private started = false
  private dbs: number[] = []
  private settle = 0

  constructor(o: TrackerOptions = {}) {
    this.sens = Math.min(5, Math.max(1, Math.round(o.sensitivity ?? 3)))
    this.awayFrames = Math.round((o.awaySeconds ?? 30) / FRAME_SEC)
  }

  setSensitivity(s: number) {
    this.sens = Math.min(5, Math.max(1, Math.round(s)))
    if (this.mode === "live") this.threshold = this.line()
  }

  /** Measure an empty room again. The person should leave the desk first. */
  startCalibration() {
    this.mode = "calibrating"
    this.baseline = []
    this.recent = []
    this.present = false
    this.quiet = 0
    this.started = true
  }

  private quietLevel = 0
  private line(): number { return Math.max(this.quietLevel * FACTOR[this.sens - 1], FLOOR[this.sens - 1]) }

  update(f: SonarFrame): PresenceReading {
    if (!this.started) this.startCalibration()
    // A jump in the tone's own level is a volume change: wait for the echo to settle before judging movement.
    const heard = f.carrierDb >= NO_TONE_DB
    if (heard) {
      this.dbs.push(f.carrierDb)
      if (this.dbs.length > 8) this.dbs.shift()
      if (this.dbs.length === 8) {
        const avg = (v: number[]) => v.reduce((a, b) => a + b, 0) / v.length
        if (Math.abs(avg(this.dbs.slice(4)) - avg(this.dbs.slice(0, 4))) > STEP_DB) { this.settle = SETTLE_FRAMES; this.dbs = [] }
      }
    } else this.dbs = []
    if (this.settle > 0) { this.settle--; f = { ...f, motion: 0 } }
    this.lost = f.carrierDb < NO_TONE_DB ? this.lost + 1 : 0
    // Half a second without the tone: say so, and do not guess. Calibration starts over when it returns.
    if (this.lost >= 1) {
      if (this.lost >= 2 && this.mode === "live") { this.mode = "calibrating"; this.baseline = []; this.present = false }
      return { state: "no-signal", level: 0, threshold: 0, calibrationLeft: CALIBRATE_SECONDS }
    }
    if (this.mode === "calibrating") {
      this.baseline.push(f.motion)
      const left = Math.max(0, Math.ceil(CALIBRATE_SECONDS - this.baseline.length * FRAME_SEC))
      if (left > 0) return { state: "calibrating", level: f.motion, threshold: 0, calibrationLeft: left }
      this.quietLevel = median(this.baseline)
      this.threshold = this.line()
      this.mode = "live"
      this.recent = []
    }
    this.recent.push(f.motion)
    if (this.recent.length > 8) this.recent.shift()
    const level = median(this.recent)
    // Movement in most of the last two seconds counts as "someone is here".
    const above = this.recent.filter((m) => m > this.threshold).length
    if (above >= 5) { this.present = true; this.quiet = 0 }
    else if (above === 0 && this.present) { if (++this.quiet >= this.awayFrames) this.present = false }
    else this.quiet = 0
    return { state: this.present ? "present" : "away", level, threshold: this.threshold, calibrationLeft: 0 }
  }
}
