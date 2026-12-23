import type { FindingWork } from "@/lib/scan"

/** Lines for "How Lathe decided": the rule, what set it off, then each fact it rested on. Empty when the scan did not record its work. */
export function workLines(work: FindingWork | undefined): string[] {
  if (!work) return []
  const lines = [`Rule: ${work.rule}`]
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
