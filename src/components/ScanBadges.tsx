import { Badge } from "@mantine/core"
import { SeverityBadge } from "@/components/Severity"
import type { Opinion, ScanFinding, Verdict } from "@/lib/scan"

/** A rule finding: the filled dot is the mark of something the scan read, not guessed. */
export function FindingBadge({ finding }: { finding: Pick<ScanFinding, "state" | "severity"> }) {
  switch (finding.state) {
    case "fixed-auto": return <Badge variant="dot" color="green">Fixed for you</Badge>
    case "fixed": return <Badge variant="dot" color="green">Fixed</Badge>
    case "put-back": return <Badge variant="dot" color="orange">Put back</Badge>
    case "waiting": return <Badge variant="dot" color="gray">Waiting</Badge>
    default: return <SeverityBadge severity={finding.severity} />
  }
}

/** Claude's opinion: an outline with no dot, so it never looks like a finding. */
export function OpinionBadge({ confidence }: { confidence: Opinion["confidence"] }) {
  return <Badge variant="outline" color="gray">Claude: {confidence}</Badge>
}

const verdicts: Record<Verdict, { color: string; label: string }> = {
  fixed: { color: "green", label: "Fixed" },
  nochange: { color: "gray", label: "No change" },
  early: { color: "orange", label: "Too early to tell" },
}
export function VerdictBadge({ verdict }: { verdict: Verdict }) {
  return <Badge variant="dot" color={verdicts[verdict].color}>{verdicts[verdict].label}</Badge>
}
