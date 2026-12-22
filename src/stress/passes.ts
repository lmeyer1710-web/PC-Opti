// A repeatable run: one warm-up that is thrown away, then several equal passes, each measured on its own, so the spread
// between them shows how steady this PC is. It is a load test for comparing a PC with itself, not a score.

export interface PassOptions { warmupSec: number; passSec: number; passes: number }
export interface PassResult { avgMs: number; fps: number }
export interface RunResult {
  passes: PassResult[]
  meanMs: number
  /** The gap between the slowest and fastest pass, as a percentage of the mean frame time. */
  spreadPct: number
}

export class PassRecorder {
  phase: "warmup" | "pass" | "done" | "cancelled" = "warmup"
  result: RunResult | null = null
  private ms = 0
  private frames = 0
  private elapsed = 0
  private done: PassResult[] = []

  constructor(private o: PassOptions) {}

  private get total() { return this.o.warmupSec + this.o.passSec * this.o.passes }

  /** 0 to 1 through the whole run. */
  get progress() {
    if (this.phase === "done") return 1
    const t = this.phase === "warmup" ? this.elapsed : this.o.warmupSec + this.done.length * this.o.passSec + this.elapsed
    return Math.min(1, t / this.total)
  }

  cancel() { if (this.phase !== "done") this.phase = "cancelled" }

  record(ms: number) {
    if (this.phase === "done" || this.phase === "cancelled") return
    this.elapsed += ms / 1000
    if (this.phase === "warmup") {
      if (this.elapsed >= this.o.warmupSec - 1e-9) { this.phase = "pass"; this.elapsed = 0 }
      return
    }
    this.ms += ms; this.frames++
    if (this.elapsed < this.o.passSec - 1e-9) return
    const avg = this.ms / this.frames
    this.done.push({ avgMs: avg, fps: 1000 / avg })
    this.ms = 0; this.frames = 0; this.elapsed = 0
    if (this.done.length >= this.o.passes) {
      const ms = this.done.map((p) => p.avgMs)
      const mean = ms.reduce((a, b) => a + b, 0) / ms.length
      this.result = { passes: this.done, meanMs: mean, spreadPct: ((Math.max(...ms) - Math.min(...ms)) / mean) * 100 }
      this.phase = "done"
    }
  }
}
