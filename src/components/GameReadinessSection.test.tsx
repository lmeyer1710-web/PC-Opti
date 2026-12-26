import { screen } from "@testing-library/react"
import { describe, expect, it } from "vitest"
import { render } from "@/test/render"
import { GameReadinessSection } from "./GameReadinessSection"

describe("GameReadinessSection", () => {
  it("lists all seven checks with their state and labels the sample", async () => {
    render(<GameReadinessSection gameId="cp2077" />)
    expect(await screen.findByText("Saves backed up")).toBeTruthy()
    expect(screen.getByText("Drive the game is on")).toBeTruthy()
    expect(screen.getAllByText("Not measured").length).toBe(5)
    expect(screen.getByText("Take a look")).toBeTruthy()
    expect(screen.getByText("Sample data, not from this PC")).toBeTruthy()
  })
})
