import type { ReactNode } from "react"
import { Stat } from "@mantine/core"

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
}

/** A number first, its plain label underneath. Never an eyebrow above it. */
export function Metric({ value, label, unit, decimals, diff, lowerIsBetter, size = "lg", color }: Props) {
  return (
    <Stat size={size}>
      <Stat.Value c={color} suffix={unit && value != null ? unit : undefined}>
        {value == null ? "–" : typeof value === "number" && decimals !== undefined ? value.toFixed(decimals) : value}
      </Stat.Value>
      <Stat.Label>{label}</Stat.Label>
      {diff !== undefined && <Stat.Diff value={diff} positiveDirection={lowerIsBetter ? "down" : "up"} />}
    </Stat>
  )
}
