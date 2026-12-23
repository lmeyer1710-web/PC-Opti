import { afterEach, describe, expect, it, vi } from "vitest"
import { MAX_GAIN, Sonifier, tickRate, toneHz } from "./sonify"

describe("tickRate", () => {
  it("is silent when there is no reading", () => { expect(tickRate(null)).toBe(0) })
  it("ticks slowly when cool and faster as it warms", () => {
    expect(tickRate(40)).toBeCloseTo(1, 5)
    expect(tickRate(65)).toBeGreaterThan(tickRate(50))
    expect(tickRate(90)).toBeGreaterThan(tickRate(65))
  })
  it("never goes past the top rate or below the bottom", () => {
    expect(tickRate(200)).toBe(tickRate(95))
    expect(tickRate(10)).toBe(tickRate(40))
    expect(tickRate(95)).toBeLessThanOrEqual(12)
  })
})

describe("toneHz", () => {
  it("rises with temperature inside a gentle range", () => {
    expect(toneHz(40)).toBeLessThan(toneHz(90))
    expect(toneHz(0)).toBeGreaterThanOrEqual(300)
    expect(toneHz(500)).toBeLessThanOrEqual(1200)
  })
})

describe("Sonifier", () => {
  afterEach(() => vi.useRealTimers())

  const fake = () => {
    const gains: number[] = []
    const starts: number[] = []
    class Ctx {
      currentTime = 0
      destination = {}
      state = "running"
      createOscillator() { return { frequency: { value: 0 }, connect() {}, start: (t: number) => starts.push(t), stop() {} } }
      createGain() { return { gain: { value: 0, setValueAtTime: (v: number) => gains.push(v), linearRampToValueAtTime: (v: number) => gains.push(v) }, connect() {} } }
      close = vi.fn(async () => {})
    }
    vi.stubGlobal("AudioContext", Ctx)
    return { gains, starts }
  }

  it("makes no sound until started", () => {
    const f = fake()
    new Sonifier()
    expect(f.starts.length).toBe(0)
  })

  it("never plays louder than the cap, even when asked to", () => {
    vi.useFakeTimers()
    const f = fake()
    const s = new Sonifier()
    s.start(); s.setVolume(5); s.setTemp(80)
    vi.advanceTimersByTime(2000)
    expect(f.starts.length).toBeGreaterThan(0)
    expect(Math.max(...f.gains)).toBeLessThanOrEqual(MAX_GAIN)
  })

  it("stops ticking after stop", () => {
    vi.useFakeTimers()
    const f = fake()
    const s = new Sonifier()
    s.start(); s.setTemp(80); vi.advanceTimersByTime(1000)
    s.stop()
    const n = f.starts.length
    vi.advanceTimersByTime(5000)
    expect(f.starts.length).toBe(n)
  })
})
