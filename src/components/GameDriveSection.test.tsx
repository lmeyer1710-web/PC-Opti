import { screen } from "@testing-library/react"
import { describe, expect, it } from "vitest"
import { render } from "@/test/render"
import { GameDriveSection } from "./GameDriveSection"

describe("GameDriveSection", () => {
  it("shows size, drive kind and the hard-drive note, labelled as a sample in the browser", async () => {
    render(<GameDriveSection gameId="cp2077" />)
    expect(await screen.findByText("Hard drive")).toBeTruthy()
    expect(screen.getByText("66.0 GB")).toBeTruthy()
    expect(screen.getByText(/Lathe does not move files/)).toBeTruthy()
    expect(screen.getByText("Sample data, not from this PC")).toBeTruthy()
  })
})
