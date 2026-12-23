import { screen } from "@testing-library/react"
import { describe, expect, it, vi } from "vitest"
import { render } from "@/test/render"
import { api, type Game } from "@/lib/api"
import { Profiles } from "./Profiles"

// Games screen with a big library: milliseconds from render to the list on screen, and how many DOM nodes it
// takes (jsdom, so only the trend counts, not the absolute time). `BENCH=1 npx vitest run src/screens/Profiles.bench.test.tsx`
// prints the numbers; without BENCH it only checks that 200 games render, so CI stays quick.
const BENCH = !!process.env.BENCH

const library = (n: number): Game[] =>
  Array.from({ length: n }, (_, i) => ({
    id: `g${i}`, name: `Game number ${i}`, store: ["Steam", "Epic", "GOG"][i % 3], exe: `game${i}.exe`, lastPlayed: "2026-12-17 22:41",
    profileActive: i % 4 === 0, profile: undefined as never,
  }))

describe("Games screen with a large library", () => {
  it.each([6, 50, 200])("renders %i games", async (n) => {
    const base = (await api.getGames())[0]
    vi.spyOn(api, "getGames").mockResolvedValue(library(n).map((g) => ({ ...g, profile: base.profile })))
    const t0 = performance.now()
    const { container } = render(<Profiles />)
    await screen.findAllByText("Game number 0")
    const ms = performance.now() - t0
    const nodes = container.querySelectorAll("*").length
    if (BENCH) console.log(`games=${n} first list ${ms.toFixed(0)} ms, ${nodes} DOM nodes`)
    expect(nodes).toBeGreaterThan(n)
    vi.restoreAllMocks()
  })
})
