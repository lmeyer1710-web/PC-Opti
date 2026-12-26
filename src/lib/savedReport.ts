/** Biggest saved report the viewer will open, in bytes. Real reports are a few KB. */
export const MAX_REPORT_BYTES = 512 * 1024

export type ReportCheck = { ok: true; text: string } | { ok: false; reason: string }

/**
 * Whether a chosen file is a report Lathe wrote: plain text or Markdown, small, and starting with Lathe's own title line.
 * Anything else is refused with a reason, so the viewer never shows an unknown file as if it were a report.
 */
export function check(name: string, size: number, text: string): ReportCheck {
  if (!/\.(txt|md)$/i.test(name)) return { ok: false, reason: "Open the .txt or .md copy of the report. Other kinds of file are not shown here." }
  if (size > MAX_REPORT_BYTES) return { ok: false, reason: "That file is much larger than a Lathe report, so it was not opened." }
  const head = text.replace(/^\uFEFF/, "").trimStart().slice(0, 200).toLowerCase()
  if (!/^(#\s*)?lathe\b.*\breport\b/.test(head.split("\n")[0] ?? "")) return { ok: false, reason: "That does not look like a report Lathe made, so it was not opened." }
  return { ok: true, text: text.replace(/^\uFEFF/, "") }
}
