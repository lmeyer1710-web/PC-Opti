import { readFileSync } from "node:fs"
import { describe, expect, it } from "vitest"

const html = readFileSync("stress.html", "utf8")
const main = readFileSync("src/stress/main.ts", "utf8")

describe("Block City loading screen", () => {
  it("shows a plain loading message from the first paint, announced politely, with no motion", () => {
    expect(html).toMatch(/<div id="loading" role="status">[^<]*Building the city/)
    expect(html).not.toMatch(/#loading[^}]*animation/)
  })
  it("goes away once the first frame has drawn, and when the 3D test cannot start", () => {
    
    expect((main.match(/\$\("loading"\)\.style\.display = "none"/g) ?? []).length).toBeGreaterThanOrEqual(2)
  })
})
