import { describe, expect, it } from "vitest"
import { workLines } from "@/lib/showWork"

describe("workLines", () => {
  it("is empty when the scan recorded no work, never invented", () => {
    expect(workLines(undefined)).toEqual([])
  })
  it("lists the rule, what set it off, then each fact with when and where", () => {
    const lines = workLines({
      rule: "dump-off", trigger: "Crash dumps are off and a crash was logged",
      facts: [
        { id: "a", label: "Crash recording", shows: "off", happened: null, source: "Registry CrashControl", readAt: null },
        { id: "b", label: "Last crash", shows: "Kernel power", happened: "2026-12-20 03:10", source: "", readAt: "2026-12-22 09:00" },
      ],
    })
    expect(lines).toEqual([
      "Rule: dump-off",
      "Set off by: Crash dumps are off and a crash was logged",
      "Crash recording: off · read from Registry CrashControl",
      "Last crash: Kernel power · happened 2026-12-20 03:10 · read 2026-12-22 09:00",
    ])
  })
  it("says how well the rule is supported, in words, after the rule", () => {
    const base = { rule: "r", trigger: "t", facts: [] }
    expect(workLines({ ...base, evidenceTier: "documented" })[1]).toMatch(/^Evidence: Documented/)
    expect(workLines({ ...base, evidenceTier: "measured" })[1]).toMatch(/^Evidence: Measured/)
    expect(workLines({ ...base, evidenceTier: "anecdote" })[1]).toMatch(/information only/)
    expect(workLines({ ...base, evidenceTier: "" })).toEqual(["Rule: r", "Set off by: t"])
  })
})
