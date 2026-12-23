import type { FindingWork } from "@/lib/scan"

/** What each evidence tier means, in the words shown under "How Lathe decided". */
export const tierText: Record<string, string> = {
  documented: "Documented: Microsoft or the maker says what this means.",
  measured: "Measured: this PC recorded it. What it means is only as strong as the rule's wording.",
  anecdote: "Anecdote: it rests on reports from people or a weak source, so it is shown as information only.",
}

/** Lines for "How Lathe decided": the rule, what set it off, then each fact it rested on. Empty when the scan did not record its work. */
export function workLines(work: FindingWork | undefined): string[] {
  if (!work) return []
  const lines = [`Rule: ${work.rule}`]
  if (work.evidenceTier && tierText[work.evidenceTier]) lines.push(`Evidence: ${tierText[work.evidenceTier]}`)
  if (work.trigger) lines.push(`Set off by: ${work.trigger}`)
  for (const f of work.facts) {
    const bits = [f.label, f.shows]
    const head = bits.filter(Boolean).join(": ")
    const when = f.happened ? `happened ${f.happened}` : ""
    const where = f.source ? `read from ${f.source}` : ""
    const read = f.readAt ? `read ${f.readAt}` : ""
    lines.push([head, when, where || read].filter(Boolean).join(" · "))
  }
  return lines
}
