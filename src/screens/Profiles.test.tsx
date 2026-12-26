import { fireEvent, screen } from "@testing-library/react"
import { describe, expect, it } from "vitest"
import { render } from "@/test/render"
import { Profiles } from "./Profiles"

describe("Games", () => {
  it("is one page per game with Launch as the primary button, and its crash and upgrades", async () => {
    render(<Profiles />)
    expect(await screen.findByRole("button", { name: "Launch with its profile" })).toBeTruthy()
    expect(await screen.findByRole("heading", { name: "Last crash" })).toBeTruthy()
    expect(await screen.findByText("DLSS 3.5.10")).toBeTruthy()
    expect(screen.getByText("Upgrades")).toBeTruthy()
  })
  it("leaves online games alone on their own page", async () => {
    render(<Profiles />)
    fireEvent.click(await screen.findByText("Fortnite"))
    expect(await screen.findByText("Online game, left alone")).toBeTruthy()
  })
  it("only shows a game its own crashes", async () => {
    render(<Profiles />)
    fireEvent.click(await screen.findByText("Baldur's Gate 3"))
    await screen.findByText("Upgrades")
    expect(screen.queryByText("Cyberpunk2077.exe")).toBeNull()
  })
})
