import { composeStories } from "@storybook/react-vite"
import { screen } from "@testing-library/react"
import { describe, expect, it } from "vitest"
import { render } from "@/test/render"
import * as stories from "./CrashCards.stories"

const { Default, OneCrash, None, Sample } = composeStories(stories)

describe("CrashCards", () => {
  it("shows a card per program, with a Game badge only for games", () => {
    render(<Default />)
    expect(screen.getByText("Cyberpunk2077.exe")).toBeTruthy()
    expect(screen.getByText("chrome.exe")).toBeTruthy()
    expect(screen.getAllByText("Game").length).toBe(1)
    expect(screen.getByText(/4 crashes, /)).toBeTruthy()
  })
  it("keeps the driver reset wording hedged", () => {
    render(<Default />)
    expect(screen.getByText(/within two minutes of 3 of them. That points at the driver or the card, but it does not prove it./)).toBeTruthy()
    expect(screen.getByText("Leads, not proof")).toBeTruthy()
  })
  it("handles a single crash", () => {
    render(<OneCrash />)
    expect(screen.getByText(/1 crash on /)).toBeTruthy()
    expect(screen.getByText(/within two minutes of it\./)).toBeTruthy()
  })
  it("labels invented crashes as sample data, and only then", () => {
    render(<Sample />)
    expect(screen.getByText("Sample data, not from this PC")).toBeTruthy()
  })
  it("shows no sample label for real data", () => {
    render(<Default />)
    expect(screen.queryByText("Sample data, not from this PC")).toBeNull()
  })
  it("renders nothing when there are no crashes", () => {
    render(<None />)
    expect(screen.queryByText("Crashes")).toBeNull()
  })
})
