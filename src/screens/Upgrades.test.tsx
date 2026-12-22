import { fireEvent, screen } from "@testing-library/react"
import { describe, expect, it } from "vitest"
import { render } from "@/test/render"
import { Upgrades } from "./Upgrades"

describe("Game upgrades", () => {
  it("labels sample games, and explains there is no speed or quality promise", async () => {
    render(<Upgrades />)
    expect(await screen.findByText("Sample games, not from this PC")).toBeTruthy()
    expect(screen.getByText(/no promise about speed or quality/)).toBeTruthy()
  })
  it("replaces a file after the preview, keeps a backup, and can restore it", async () => {
    render(<Upgrades />)
    fireEvent.click(await screen.findByRole("button", { name: "Preview" }))
    fireEvent.click(await screen.findByRole("button", { name: "Replace 1 file" }))
    expect(await screen.findByText("DLSS 3.7.10")).toBeTruthy()
    expect(screen.getAllByRole("button", { name: "Restore" }).length).toBe(2)
  })
})
