import { screen } from "@testing-library/react"
import { describe, expect, it } from "vitest"
import { render } from "@/test/render"
import { Fans } from "./Fans"

describe("Fans", () => {
  it("says what setup installs before asking to install it", async () => {
    render(<Fans />)
    expect(await screen.findByText("What setup installs")).toBeTruthy()
    expect(screen.getByText(/LibreHardwareMonitor, from NuGet/)).toBeTruthy()
    expect(screen.getByText(/PawnIO, installed through winget or from its GitHub release, with its signature checked/)).toBeTruthy()
    expect(screen.getByRole("button", { name: "Set up fan control" })).toBeTruthy()
  })
})
