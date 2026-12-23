import { describe, expect, it } from "vitest"
import { goertzelDb, PresenceTracker, SonarFrontEnd, type SonarFrame } from "./sonar"

const SR = 48000
const F = 20000

// A small deterministic noise source, so the tests give the same answer every run.
const rng = (seed: number) => () => ((seed = (seed * 1664525 + 1013904223) >>> 0) / 2 ** 32 - 0.5) * 2

interface Room {
  /** Seconds of audio. */
  sec: number
  /** Amplitude of the tone as the mic hears it straight from the speaker. */
  direct?: number
  /** A fixed echo off the walls and desk. */
  wall?: number
  /** Echo off a person: amplitude, and how the path length changes over time (metres). */
  person?: { amp: number; path: (t: number) => number }
  /** Slow volume drift, as a share of the direct tone. */
  drift?: number
  noise?: number
  carrier?: number
  seed?: number
}

/** One mic signal: the direct tone, a fixed echo, a moving echo and a little noise. */
function mic(r: Room, startSec = 0): Float32Array {
  const n = Math.round(r.sec * SR)
  const out = new Float32Array(n)
  const noise = rng(r.seed ?? 7)
  const f = r.carrier ?? F
  for (let i = 0; i < n; i++) {
    const t = startSec + i / SR
    const w = 2 * Math.PI * f * t
    const vol = 1 + (r.drift ?? 0) * Math.sin(2 * Math.PI * 0.05 * t)
    let x = (r.direct ?? 0.05) * vol * Math.cos(w) + (r.wall ?? 0.01) * vol * Math.cos(w + 1.1)
    if (r.person) x += r.person.amp * vol * Math.cos(w - (2 * Math.PI * f * r.person.path(t)) / 343)
    out[i] = x + (r.noise ?? 0.0002) * noise()
  }
  return out
}

/** Someone at the desk: breathing (about 0.3 Hz, a few millimetres) and now and then a burst of typing. */
const sitting = (t: number) => 0.6 + 0.004 * Math.sin(2 * Math.PI * 0.3 * t) + (Math.floor(t) % 4 === 0 ? 0.01 * Math.sin(2 * Math.PI * 3 * t) : 0)

function frames(x: Float32Array, fe = new SonarFrontEnd(SR, F)): SonarFrame[] {
  return fe.push(x)
}
const mean = (v: number[]) => v.reduce((a, b) => a + b, 0) / v.length

describe("goertzelDb", () => {
  it("finds the loudest tone and ignores the others", () => {
    const x = mic({ sec: 0.5, direct: 0.1, wall: 0, noise: 0 })
    const at = (f: number) => goertzelDb(x, SR, f)
    expect(at(20000)).toBeGreaterThan(at(19000) + 30)
    expect(at(20000)).toBeGreaterThan(at(21000) + 30)
    expect(at(20000)).toBeCloseTo(20 * Math.log10(0.1), 0)
  })
})

describe("SonarFrontEnd", () => {
  it("reports the tone level and little motion in an empty room", () => {
    const f = frames(mic({ sec: 20 }))
    const last = f.slice(10)
    expect(mean(last.map((x) => x.carrierDb))).toBeCloseTo(20 * Math.log10(0.0553), 0)
    expect(Math.max(...last.map((x) => x.motion))).toBeLessThan(0.01)
  })

  it("sees far more motion when someone sits and breathes and types in the echo path", () => {
    const empty = frames(mic({ sec: 30 })).slice(16)
    const person = frames(mic({ sec: 30, person: { amp: 0.01, path: sitting } })).slice(16)
    expect(mean(person.map((x) => x.motion))).toBeGreaterThan(8 * mean(empty.map((x) => x.motion)))
  })

  it("hears no tone when the speaker or mic cannot do 20 kHz", () => {
    const f = frames(mic({ sec: 10, direct: 0, wall: 0, noise: 0.001 }))
    expect(Math.max(...f.map((x) => x.carrierDb))).toBeLessThan(-60)
  })

  it("gives the same frames however the audio is cut into blocks", () => {
    const x = mic({ sec: 6, person: { amp: 0.01, path: sitting } })
    const whole = frames(x)
    const fe = new SonarFrontEnd(SR, F)
    const parts: SonarFrame[] = []
    for (let i = 0; i < x.length; i += 997) parts.push(...fe.push(x.subarray(i, i + 997)))
    expect(parts.length).toBe(whole.length)
    for (let i = 0; i < whole.length; i++) expect(parts[i].motion).toBeCloseTo(whole[i].motion, 9)
  })
})

/** Feeds a tracker a scene, second by second, and says what it believed at each step. */
function run(tracker: PresenceTracker, fe: SonarFrontEnd, r: Room, startSec: number): string[] {
  const out: string[] = []
  for (const fr of fe.push(mic(r, startSec))) out.push(tracker.update(fr).state)
  return out
}

function calibrated(sensitivity = 3) {
  const fe = new SonarFrontEnd(SR, F)
  const tr = new PresenceTracker({ sensitivity })
  tr.startCalibration()
  const states = run(tr, fe, { sec: 21 }, 0)
  return { fe, tr, states, t: 21 }
}

describe("PresenceTracker", () => {
  it("calibrates on an empty room, then says away", () => {
    const { states } = calibrated()
    expect(states[0]).toBe("calibrating")
    expect(states[states.length - 1]).toBe("away")
  })

  it("says present within a few seconds of someone sitting down, and stays present", () => {
    const { fe, tr, t } = calibrated()
    const s = run(tr, fe, { sec: 30, person: { amp: 0.01, path: sitting } }, t)
    const first = s.indexOf("present")
    expect(first).toBeGreaterThan(-1)
    expect(first * 0.25).toBeLessThan(6)
    expect(s.slice(first + 8)).not.toContain("away")
  })

  it("says away only after a whole quiet stretch, not at the first still moment", () => {
    const { fe, tr, t } = calibrated()
    const during = run(tr, fe, { sec: 20, person: { amp: 0.01, path: sitting } }, t)
    expect(during[during.length - 1]).toBe("present")
    const s = run(tr, fe, { sec: 50 }, t + 20)
    const gone = s.indexOf("away")
    expect(gone).toBeGreaterThan(-1)
    expect(gone * 0.25).toBeGreaterThan(25)
  })

  it("keeps an empty room away over a long time without false alarms", () => {
    const { fe, tr, t } = calibrated()
    const s = run(tr, fe, { sec: 120, seed: 99 }, t)
    expect(s).not.toContain("present")
  }, 60000)

  it("says no signal, never away, when the tone is lost", () => {
    const { fe, tr, t } = calibrated()
    const s = run(tr, fe, { sec: 8, direct: 0, wall: 0, noise: 0.001 }, t)
    expect(s[s.length - 1]).toBe("no-signal")
    expect(s).not.toContain("away")
  })

  it("is not fooled by a slow drift in volume, nor by turning the volume up or down", () => {
    const { fe, tr, t } = calibrated()
    expect(run(tr, fe, { sec: 60, drift: 0.03 }, t)).not.toContain("present")
    // The volume doubles at 80 s and halves again at 100 s: each jump is a step, not a person.
    const loud = run(tr, fe, { sec: 20, direct: 0.1, wall: 0.02 }, t + 60)
    const back = run(tr, fe, { sec: 20 }, t + 80)
    expect([...loud, ...back]).not.toContain("present")
  }, 60000)

  it("lower sensitivity needs a bigger movement", () => {
    const small = { amp: 0.0025, path: sitting }
    const count = (sens: number) => {
      const { fe, tr, t } = calibrated(sens)
      return run(tr, fe, { sec: 30, person: small }, t).filter((x) => x === "present").length
    }
    expect(count(5)).toBeGreaterThan(0)
    expect(count(1)).toBe(0)
  })

  it("still sees a real person at the lowest sensitivity", () => {
    const { fe, tr, t } = calibrated(1)
    expect(run(tr, fe, { sec: 30, person: { amp: 0.01, path: sitting } }, t)).toContain("present")
  })

  it("starts calibrating again on request", () => {
    const { fe, tr, t } = calibrated()
    tr.startCalibration()
    expect(run(tr, fe, { sec: 1 }, t)[0]).toBe("calibrating")
  })
})
