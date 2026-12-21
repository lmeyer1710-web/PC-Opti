import { Badge } from "@mantine/core"
import type { Risk, Severity as Sev } from "@/lib/api"

const sev: Record<Sev, { color: string; label: string }> = {
  problem: { color: "red", label: "Problem" },
  warn: { color: "yellow", label: "Worth fixing" },
  info: { color: "gray", label: "Optional" },
  ok: { color: "green", label: "OK" },
}
export const severityLabel = (s: Sev) => sev[s].label

export function SeverityBadge({ severity }: { severity: Sev }) {
  return <Badge variant="dot" color={sev[severity].color}>{sev[severity].label}</Badge>
}

/** Low risk is the norm and stays silent; only medium and high get a mark. */
export function RiskBadge({ risk }: { risk: Risk }) {
  if (risk === "low") return null
  return <Badge variant="light" color={risk === "high" ? "red" : "yellow"}>{risk === "high" ? "High risk" : "Medium risk"}</Badge>
}
