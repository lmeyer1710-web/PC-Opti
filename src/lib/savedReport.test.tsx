import { describe, expect, it } from "vitest"
import { check, MAX_REPORT_BYTES } from "@/lib/savedReport"

const good = "Lathe support report\nMade by Lathe 0.9.5 for the scan of 2026-12-22.\n"

describe("saved report check", () => {
  it("accepts a Lathe support report as .txt and a Markdown report with a heading", () => {
    expect(check("report.txt", good.length, good).ok).toBe(true)
    expect(check("scan.md", 30, "# Lathe scan report\n\nFindings: 2\n").ok).toBe(true)
    expect(check("scan.txt", 30, "\uFEFFLathe support report\n")).toEqual({ ok: true, text: "Lathe support report\n" })
  })
  it("refuses other kinds of file, big files, and text that is not a Lathe report, each with a reason", () => {
    for (const r of [check("page.html", 10, good), check("a.json", 10, good), check("a.txt", MAX_REPORT_BYTES + 1, good), check("a.txt", 10, "hello\nLathe report"), check("a.txt", 10, "")]) {
      expect(r.ok).toBe(false)
      expect(!r.ok && r.reason.length).toBeGreaterThan(10)
    }
  })
})
