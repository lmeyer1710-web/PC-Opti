import { describe, expect, it } from "vitest"
import { readFileSync, readdirSync } from "node:fs"
import { join } from "node:path"

// Wording audit for the screens' own text (the Rust side checks the scan's rule text the same way). Lathe never
// promises speed: no fps or ping gains, no hype. A sentence may still *deny* a promise ("won't see a large boost",
// "does not change in-game ping"), so a line is allowed when it plainly says no.
const BANNED = [
  "boost", "free fps", "speed up", "speed-up", "supercharge", "turbocharge", "unlock", "guarantee", "maximize", "maximise",
  "blazing", "lightning", "instantly fix", "will fix", "will make your", "optimize your", "optimise your", "more fps",
  "higher fps", "lower ping", "ping will", "no more lag", "lag-free", "stutter-free", "crush", "massive", "huge",
]
const DENIES = ["won't see", "does not", "doesn't", "not a ", "no promise", "never "]

const sources = () => {
  const read = (d: string) => readdirSync(d).filter((f) => /\.tsx?$/.test(f) && !/\.(test|stories)\.tsx?$/.test(f)).map((f) => join(d, f))
  return [...read("src/lib"), ...read("src/screens"), ...read("src/components")]
}

describe("wording audit", () => {
  it("no shipped text promises speed or uses hype words", () => {
    const hits: string[] = []
    for (const file of sources()) {
      readFileSync(file, "utf8").split("\n").forEach((line, i) => {
        const t = line.trim()
        if (t.startsWith("//") || t.startsWith("*") || t.startsWith("/*")) return
        const lower = t.toLowerCase()
        if (DENIES.some((d) => lower.includes(d))) return
        for (const b of BANNED) if (lower.includes(b)) hits.push(`${file}:${i + 1} "${b}"`)
      })
    }
    expect(hits).toEqual([])
  })

  it("the list of banned phrases catches what it should", () => {
    expect(BANNED.some((b) => "Free FPS boost".toLowerCase().includes(b))).toBe(true)
    expect(sources().length).toBeGreaterThan(20)
  })
})
