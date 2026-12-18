import type { Risk as RiskLevel, TweakStatus } from "@/lib/api"
import { cn } from "@/lib/utils"

const riskColor: Record<RiskLevel, string> = { low: "bg-risk-low", medium: "bg-risk-medium", high: "bg-risk-high" }
const riskLabel: Record<RiskLevel, string> = { low: "Low", medium: "Medium", high: "High" }

export function Risk({ level }: { level: RiskLevel }) {
  return (
    <span className="inline-flex items-center gap-2">
      <span aria-hidden className={cn("size-1.5 circle", riskColor[level])} />
      {riskLabel[level]}
    </span>
  )
}

const statusClass: Record<TweakStatus, string> = { applied: "text-cyan", "not-applied": "text-fg-muted", unavailable: "text-fg-dim" }
const statusLabel: Record<TweakStatus, string> = { applied: "Applied", "not-applied": "Not applied", unavailable: "Not available" }

export function Status({ status }: { status: TweakStatus }) {
  return <span className={statusClass[status]}>{statusLabel[status]}</span>
}
