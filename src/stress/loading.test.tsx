import { readFileSync } from "node:fs"
import { screen } from "@testing-library/react"
import { describe, expect, it } from "vitest"
import { render } from "@/test/render"
import { StatusOverlay } from "./hud/StatusOverlay"

const html = readFileSync("stress.html", "utf8")
const main = readFileSync("src/stress/main.ts", "utf8")

describe("Block City loading screen", () => {
  it("shows a plain loading message, announced politely", () => {
    render(<StatusOverlay loading error={null} onStop={() => {}} />)
    expect(screen.getByRole("status").textContent).toContain("Building the city…")
  })
  it("is drawn by the HUD, which loads before the game so it can show why the game can't start", () => {
    expect(html.indexOf("/src/stress/hud.tsx")).toBeGreaterThan(-1)
    expect(html.indexOf("/src/stress/hud.tsx")).toBeLessThan(html.indexOf("/src/stress/main.ts"))
  })
  it("goes away once the first frame has drawn, and when the 3D test cannot start", () => {
    expect(main).toMatch(/requestAnimationFrame\(\(\) => \{ loaded = true; stressStore\.patch\(\{ loading: false \}\) \}\)/)
    expect(main).toMatch(/stressStore\.patch\(\{ error: msg, loading: false \}\)/)
  })
})
