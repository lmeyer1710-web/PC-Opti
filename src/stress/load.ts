// How hard the stress test pushes the graphics card. A level is a bundle of things that each cost GPU time: how sharp
// the picture is, how detailed the shadows are, and how many times the whole city is drawn per frame.

export const MAX_LEVEL = 30

export interface LoadSettings {
  /** Render sharpness against the window's size. */
  pixelRatio: number
  /** Shadow map side in pixels. */
  shadowSize: number
  /** How many times the scene is drawn each frame. */
  passes: number
  /** Ambient occlusion and bloom, from the middle of the scale upwards. */
  occlusion: boolean
  bloom: boolean
  /** Screen-space reflections on glass and wet ground (demolition block only), traced at half size, then at full size. */
  reflections: boolean
  sharpReflections: boolean
  /** How many splinters and sparks a blast may keep alive at once. Oldest are reused first. */
  debris: number
}

export const DEBRIS_CAPS = { off: 0, light: 300, normal: 1000, heavy: 2500 } as const
export type DebrisSetting = keyof typeof DEBRIS_CAPS | "auto"

/** The debris cap for a setting; "auto" follows the load level. */
export const debrisCap = (setting: DebrisSetting, level: number) => setting === "auto" ? (level <= 10 ? 300 : level <= 20 ? 1000 : 2500) : DEBRIS_CAPS[setting]

export function settingsFor(level: number): LoadSettings {
  const l = Math.min(MAX_LEVEL, Math.max(1, Math.round(level)))
  return {
    pixelRatio: Math.min(2, 0.5 + 0.15 * l),
    shadowSize: [512, 1024, 2048, 4096][Math.min(3, Math.floor((l - 1) / 3))],
    passes: 1 + Math.floor(Math.max(0, l - 10) / 2),
    occlusion: l >= 8,
    bloom: l >= 12,
    reflections: l >= 10,
    sharpReflections: l >= 20,
    debris: debrisCap("auto", l),
  }
}

/** A frame quicker than this means the card has room; slower than the other means it is struggling. */
export const FAST_MS = 30
export const SLOW_MS = 55
const BATCH = 20

/**
 * Keeps the card busy without making the game unplayable: in auto mode it steps the level up while frames are quick and
 * down when they are slow. A fan test needs the card at full load, so the target is a frame time near 30 to 50 ms.
 */
export class LoadController {
  level: number
  auto = true
  /** The average of the last full batch of frames, in ms. 0 before the first batch. */
  frameMs = 0
  private sum = 0
  private count = 0

  constructor(level = 5) { this.level = Math.min(MAX_LEVEL, Math.max(1, Math.round(level))) }

  set(level: number) { this.level = Math.min(MAX_LEVEL, Math.max(1, Math.round(level))) }

  record(ms: number) {
    this.sum += ms
    if (++this.count < BATCH) return
    this.frameMs = this.sum / this.count
    this.sum = 0; this.count = 0
    if (!this.auto) return
    if (this.frameMs < FAST_MS) this.set(this.level + 1)
    else if (this.frameMs > SLOW_MS) this.set(this.level - 1)
  }
}
