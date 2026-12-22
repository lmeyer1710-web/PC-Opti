import { existsSync, readdirSync, readFileSync, statSync } from "node:fs"
import { join } from "node:path"
import { describe, expect, it } from "vitest"

// main.tsx loads Mantine's styles one component at a time (the full sheet is 317 kB, this is about 180 kB).
// A component used in the app whose stylesheet is missing would render unstyled, so this keeps the two in step.
const files = (d: string): string[] => readdirSync(d).flatMap((f) => (statSync(join(d, f)).isDirectory() ? files(join(d, f)) : [join(d, f)]))

describe("Mantine styles", () => {
  it("loads the stylesheet of every Mantine component the app imports", () => {
    const main = readFileSync("src/main.tsx", "utf8")
    const loaded = new Set([...main.matchAll(/@mantine\/core\/styles\/([\w-]+)\.css/g)].map((m) => m[1]))
    const used = new Set<string>()
    for (const f of files("src").filter((f) => /\.tsx?$/.test(f) && !/\.test\.tsx?$/.test(f) && !/\.stories\.tsx$/.test(f))) {
      for (const m of readFileSync(f, "utf8").matchAll(/import\s*\{([^}]*)\}\s*from\s*"@mantine\/core"/g)) {
        m[1].split(",").map((s) => s.replace(/\btype\b/, "").trim()).filter(Boolean).forEach((n) => used.add(n))
      }
    }
    const missing = [...used].filter((n) => existsSync(`node_modules/@mantine/core/styles/${n}.css`) && !loaded.has(n))
    expect(missing).toEqual([])
    expect(loaded.has("FloatingIndicator")).toBe(true) // SegmentedControl draws its highlight with it
  })
})
