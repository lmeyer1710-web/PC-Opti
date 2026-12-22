// Desk sonar, the part that touches the speaker and the microphone. Everything it hears is turned into numbers at once
// (see sonar.ts) and dropped. Nothing is recorded, saved or sent anywhere.
import { useCallback, useEffect, useRef, useState } from "react"
import { PresenceTracker, SonarFrontEnd, type PresenceReading, type PresenceState, type SonarFrame } from "@/lib/sonar"

export const TONE_HZ = 20000
/** The loudest the tone is ever played, as a share of full volume. The default is lower. */
export const MAX_VOLUME = 0.2
export const DEFAULT_VOLUME = 0.08
const FADE_SECONDS = 1

export interface SonarEngine {
  /** Asks for the microphone, starts the tone and calls `onFrames` with what it hears. Rejects with a SonarError. */
  start(onFrames: (f: SonarFrame[]) => void): Promise<void>
  /** Fades the tone out and releases the microphone and speaker. Safe to call twice. */
  stop(): void
  setVolume(v: number): void
}

export type SonarErrorKind = "denied" | "no-mic" | "too-slow" | "unsupported"
export class SonarError extends Error {
  constructor(readonly kind: SonarErrorKind, message: string) { super(message) }
}

/** The real engine, built on the browser's audio. Swapped for a fake in tests. */
export const sonarEngine = { create: (volume = DEFAULT_VOLUME): SonarEngine => new BrowserEngine(volume) }

class BrowserEngine implements SonarEngine {
  private ctx: AudioContext | null = null
  private stream: MediaStream | null = null
  private gain: GainNode | null = null
  private osc: OscillatorNode | null = null
  private node: ScriptProcessorNode | null = null
  private volume: number
  /** Set by stop(), including while the permission prompt is still open, so a late "yes" starts nothing. */
  private stopped = false

  constructor(volume: number) { this.volume = Math.min(MAX_VOLUME, Math.max(0, volume)) }

  async start(onFrames: (f: SonarFrame[]) => void) {
    if (!navigator.mediaDevices?.getUserMedia || typeof AudioContext === "undefined") throw new SonarError("unsupported", "This window can't use the microphone.")
    if (this.stopped) throw new SonarError("unsupported", "Stopped before it started.")
    try {
      // Voice processing would cancel the very tone we are listening for.
      this.stream = await navigator.mediaDevices.getUserMedia({ audio: { echoCancellation: false, noiseSuppression: false, autoGainControl: false }, video: false })
    } catch (e) {
      const name = (e as DOMException)?.name
      if (name === "NotAllowedError" || name === "SecurityError") throw new SonarError("denied", "Microphone access was refused.")
      throw new SonarError("no-mic", "No microphone was found.")
    }
    if (this.stopped) { this.stream.getTracks().forEach((t) => t.stop()); this.stream = null; throw new SonarError("unsupported", "Stopped before it started.") }
    const ctx = new AudioContext({ sampleRate: 48000 })
    this.ctx = ctx
    if (ctx.sampleRate < 44000) { this.stop(); throw new SonarError("too-slow", "This sound setup can't play a tone this high.") }
    const front = new SonarFrontEnd(ctx.sampleRate, TONE_HZ)
    const osc = ctx.createOscillator()
    osc.frequency.value = TONE_HZ
    const gain = ctx.createGain()
    gain.gain.value = 0
    osc.connect(gain).connect(ctx.destination)
    // The microphone goes into a processor whose output is silent, so the mic is never played back.
    const src = ctx.createMediaStreamSource(this.stream)
    const node = ctx.createScriptProcessor(4096, 1, 1)
    node.onaudioprocess = (ev) => {
      const frames = front.push(ev.inputBuffer.getChannelData(0))
      if (frames.length) onFrames(frames)
    }
    const mute = ctx.createGain()
    mute.gain.value = 0
    src.connect(node).connect(mute).connect(ctx.destination)
    if (this.stopped) { this.stop(); throw new SonarError("unsupported", "Stopped before it started.") }
    osc.start()
    gain.gain.setValueAtTime(0, ctx.currentTime)
    gain.gain.linearRampToValueAtTime(this.volume, ctx.currentTime + FADE_SECONDS)
    this.osc = osc; this.gain = gain; this.node = node
  }

  setVolume(v: number) {
    this.volume = Math.min(MAX_VOLUME, Math.max(0, v))
    if (this.ctx && this.gain) this.gain.gain.setTargetAtTime(this.volume, this.ctx.currentTime, 0.2)
  }

  stop() {
    this.stopped = true
    if (this.node) this.node.onaudioprocess = null
    this.stream?.getTracks().forEach((t) => t.stop())
    const { ctx, gain, osc } = this
    this.ctx = this.stream = this.gain = this.osc = this.node = null
    if (!ctx) return
    // Fade the tone out so it ends without a click, then let go of the speaker.
    if (gain && osc) { gain.gain.cancelScheduledValues(ctx.currentTime); gain.gain.setTargetAtTime(0, ctx.currentTime, 0.1); osc.stop(ctx.currentTime + 0.5) }
    window.setTimeout(() => { void ctx.close() }, 700)
  }
}

export type SonarRun = "idle" | "starting" | "running" | "failed"

export interface SonarView {
  run: SonarRun
  error: SonarError | null
  reading: PresenceReading | null
  /** The state at each second, newest last, at most 60. */
  history: PresenceState[]
  carrierDb: number
  start: () => void
  stop: () => void
  recalibrate: () => void
  setSensitivity: (n: number) => void
  setVolume: (v: number) => void
}

export function useSonar(): SonarView {
  const [run, setRun] = useState<SonarRun>("idle")
  const [error, setError] = useState<SonarError | null>(null)
  const [reading, setReading] = useState<PresenceReading | null>(null)
  const [history, setHistory] = useState<PresenceState[]>([])
  const [carrierDb, setCarrierDb] = useState(-100)
  const engine = useRef<SonarEngine | null>(null)
  const tracker = useRef(new PresenceTracker())
  const volume = useRef(DEFAULT_VOLUME)
  const sens = useRef(3)
  const secondFrames = useRef(0)

  const stop = useCallback(() => {
    engine.current?.stop()
    engine.current = null
    setRun((r) => (r === "failed" ? r : "idle"))
    setReading(null)
  }, [])

  const start = useCallback(() => {
    if (engine.current) return
    setError(null); setHistory([]); setRun("starting")
    tracker.current = new PresenceTracker({ sensitivity: sens.current })
    tracker.current.startCalibration()
    const e = sonarEngine.create(volume.current)
    engine.current = e
    e.start((frames) => {
      let last: PresenceReading | null = null
      for (const f of frames) {
        last = tracker.current.update(f)
        setCarrierDb(f.carrierDb)
        // Four frames make a second of history.
        if (++secondFrames.current % 4 === 0) setHistory((h) => [...h.slice(-59), last!.state])
      }
      if (last) setReading(last)
    }).then(() => setRun((r) => (engine.current === e ? "running" : r)), (err) => {
      if (engine.current !== e) return
      engine.current = null
      e.stop()
      setError(err instanceof SonarError ? err : new SonarError("unsupported", "The sonar could not start."))
      setRun("failed")
    })
  }, [])

  // The microphone is never left on behind another screen.
  useEffect(() => () => { engine.current?.stop(); engine.current = null }, [])

  return {
    run, error, reading, history, carrierDb, start, stop,
    recalibrate: () => { tracker.current.startCalibration(); setHistory([]) },
    setSensitivity: (n) => { sens.current = n; tracker.current.setSensitivity(n) },
    setVolume: (v) => { volume.current = v; engine.current?.setVolume(v) },
  }
}
