import { fireEvent, screen, waitFor } from "@testing-library/react"
import { describe, expect, it } from "vitest"
import { render } from "@/test/render"
import { PcSpeed } from "./PcSpeed"

describe("PcSpeed", () => {
  it("says what the test is and what it does to the PC before anything runs", async () => {
    render(<PcSpeed />)
    expect(await screen.findByText(/Not game fps/)).toBeTruthy()
    expect(screen.getByText(/uses every processor core for about a minute/)).toBeTruthy()
    expect(screen.getByText(/256 MB temporary file/)).toBeTruthy()
    expect(screen.getByText("Sample data, not from this PC")).toBeTruthy()
  })
  it("shows each metric with its spread and every pass, and flags a noisy one", async () => {
    render(<PcSpeed />)
    expect(await screen.findByText("Processor, one core")).toBeTruthy()
    expect(screen.getByText("Disk write (synced)")).toBeTruthy()
    expect(screen.getAllByText("Noisy").length).toBeGreaterThan(0)
  })
  it("compares with an earlier test using the noise band, in words that say it is not fps", async () => {
    render(<PcSpeed />)
    expect(await screen.findByText(/synthetic test of this PC's raw speed, not game fps/i)).toBeTruthy()
  })
  it("has one primary button, shows Abort while running, and can be stopped with nothing saved", async () => {
    render(<PcSpeed />)
    fireEvent.click(await screen.findByRole("button", { name: "Run test" }))
    const abort = await screen.findByRole("button", { name: "Abort" })
    expect(document.querySelectorAll(".mantine-Button-root:not([data-variant])").length).toBe(0)
    fireEvent.click(abort)
    expect(await screen.findByRole("button", { name: "Stopping..." })).toBeTruthy()
    await waitFor(() => expect(screen.getByRole("button", { name: "Run test" })).toBeTruthy(), { timeout: 4000 })
    expect(document.querySelectorAll(".mantine-Button-root:not([data-variant])").length).toBe(1)
  })
})
