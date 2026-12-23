// Temperature as a quiet tick: the warmer the part, the faster and slightly higher the tick. Off until started, volume capped,
// and nothing is recorded. It uses the temperatures the app already reads.

export const MAX_GAIN = 0.12
export const DEFAULT_GAIN = 0.05
const COOL = 40
const HOT = 95

const clamp = (v: number, lo: number, hi: number) => Math.min(hi, Math.max(lo, v))
const frac = (t: number) => (clamp(t, COOL, HOT) - COOL) / (HOT - COOL)

/** Ticks a second: 1 at 40 C and below, 12 at 95 C and above. null (no sensor) is silent. */
export const tickRate = (temp: number | null) => (temp === null ? 0 : 1 + frac(temp) * 11)

/** Pitch of a tick, 400 Hz when cool up to 900 Hz when hot. */
export const toneHz = (temp: number) => 400 + frac(temp) * 500

export class Sonifier {
  private ctx: AudioContext | null = null
  private timer: ReturnType<typeof setTimeout> | null = null
  private temp: number | null = null
  private gain = DEFAULT_GAIN

  get running() { return this.ctx !== null }

  setTemp(t: number | null) { this.temp = t }
  setVolume(g: number) { this.gain = clamp(g, 0, MAX_GAIN) }

  start() {
    if (this.ctx || typeof AudioContext === "undefined") return
    this.ctx = new AudioContext()
    this.loop()
  }

  stop() {
    if (this.timer) clearTimeout(this.timer)
    this.timer = null
    void this.ctx?.close()
    this.ctx = null
  }

  private loop = () => {
    const ctx = this.ctx
    if (!ctx) return
    const rate = tickRate(this.temp)
    if (rate > 0 && this.temp !== null) this.tick(ctx, toneHz(this.temp))
    this.timer = setTimeout(this.loop, rate > 0 ? 1000 / rate : 500)
  }

  private tick(ctx: AudioContext, hz: number) {
    const osc = ctx.createOscillator()
    const g = ctx.createGain()
    osc.frequency.value = hz
    osc.connect(g); g.connect(ctx.destination)
    const t = ctx.currentTime
    g.gain.setValueAtTime(0, t)
    g.gain.linearRampToValueAtTime(Math.min(this.gain, MAX_GAIN), t + 0.005)
    g.gain.linearRampToValueAtTime(0, t + 0.06)
    osc.start(t); osc.stop(t + 0.07)
  }
}
