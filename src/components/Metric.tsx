import type { ReactNode } from "react"
import { Stat } from "@mantine/core"
import { useCountUp } from "@/lib/useCountUp"

interface Props {
  /** null shows a dash: the value isn't available. */
  value: number | string | null
  label: ReactNode
  unit?: string
  decimals?: number
  /** Change against a baseline, in percent. */
  diff?: number
  /** For latency, stutters and temperatures a drop is the improvement. */
  lowerIsBetter?: boolean
  size?: "md" | "lg" | "xl"
  color?: string
  /** Counts up to the number when the screen opens. Leave off for numbers that change every second. */
  countUp?: boolean
}

/** A number first, its plain label underneath. Never an eyebrow above it. */
export function Metric({ value, label, unit, decimals, diff, lowerIsBetter, size = "lg", color, countUp }: Props) {
  const counted = useCountUp(countUp && typeof value === "number" ? value : null)
  // While a number is still counting up, assistive tech and copy actions get the final value, not a half-way one.
  const counting = counted != null && counted !== value && typeof value === "number"
  const final = counting ? (decimals !== undefined ? value.toFixed(decimals) : String(Math.round(value))) : undefined
  return (
    <Stat size={size}>
      <Stat.Value c={color} suffix={unit && value != null ? unit : undefined} {...(final ? { role: "img", "aria-label": `${final}${unit ?? ""}` } : {})}>
        {counted != null ? (decimals !== undefined ? counted.toFixed(decimals) : Math.round(counted)) : value == null ? "–" : typeof value === "number" && decimals !== undefined ? value.toFixed(decimals) : value}
      </Stat.Value>
      <Stat.Label>{label}</Stat.Label>
      {diff !== undefined && <Stat.Diff value={diff} positiveDirection={lowerIsBetter ? "down" : "up"} />}
    </Stat>
  )
}
