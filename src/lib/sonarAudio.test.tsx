import { afterEach, describe, expect, it, vi } from "vitest"
import { sonarEngine } from "./sonarAudio"

const stopTrack = vi.fn()
const oscStart = vi.fn()

class FakeCtx {
  sampleRate = 48000
  currentTime = 0
  destination = {}
  static made = 0
  constructor() { FakeCtx.made++ }
  createOscillator() { return { frequency: { value: 0 }, connect: (n: unknown) => n, start: oscStart, stop: vi.fn() } }
  createGain() { return { gain: { value: 0, setValueAtTime: vi.fn(), linearRampToValueAtTime: vi.fn(), cancelScheduledValues: vi.fn(), setTargetAtTime: vi.fn() }, connect: (n: unknown) => n } }
  createMediaStreamSource() { return { connect: (n: unknown) => n } }
  createScriptProcessor() { return { connect: (n: unknown) => n, onaudioprocess: null } }
  close = vi.fn(async () => {})
}

afterEach(() => { vi.unstubAllGlobals(); stopTrack.mockClear(); oscStart.mockClear(); FakeCtx.made = 0 })

describe("sonar engine stopped while the permission prompt is open", () => {
  it("releases the microphone and plays no tone when 'allow' arrives after Stop", async () => {
    let allow: (s: unknown) => void = () => {}
    vi.stubGlobal("AudioContext", FakeCtx)
    Object.defineProperty(navigator, "mediaDevices", { configurable: true, value: { getUserMedia: () => new Promise((r) => { allow = r }) } })
    const engine = sonarEngine.create()
    const started = engine.start(() => {})
    engine.stop()
    allow({ getTracks: () => [{ stop: stopTrack }] })
    await expect(started).rejects.toBeTruthy()
    expect(stopTrack).toHaveBeenCalled()
    expect(oscStart).not.toHaveBeenCalled()
    expect(FakeCtx.made).toBe(0)
  })
})
