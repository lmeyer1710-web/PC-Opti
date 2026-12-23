import { MAX_LEVEL } from "../load"

export const BANDS = [
  { value: "light", label: "Light", level: 3, detail: "Few cars and people, no shadows, lower resolution." },
  { value: "medium", label: "Medium", level: 10, detail: "A busy street with soft shadows." },
  { value: "heavy", label: "Heavy", level: 20, detail: "Dense traffic, long view, sharp shadows." },
  { value: "max", label: "Max", level: MAX_LEVEL, detail: "Everything at once. The GPU works hard and the fans spin up." },
] as const

/** The band a level belongs to: the highest one whose level it has reached. */
export function bandOf(level: number) {
  let found: (typeof BANDS)[number] = BANDS[0]
  for (const b of BANDS) if (level >= b.level - 1) found = b
  return found
}
