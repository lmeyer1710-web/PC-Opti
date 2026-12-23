import { fireEvent, screen } from "@testing-library/react"
import { describe, expect, it } from "vitest"
import { render } from "@/test/render"
import { WakeCheck } from "./WakeCheck"

describe("WakeCheck", () => {
  it("runs only on a click, labels the sample, and says its causes are guesses", async () => {
    render(<WakeCheck />)
    expect(screen.queryByText(/Possibly/)).toBeNull()
    fireEvent.click(screen.getByRole("button", { name: "Check what woke this PC" }))
    expect(await screen.findByText(/Possibly: the last wake came from a device/)).toBeTruthy()
    expect(screen.getByText("Sample data, not from this PC")).toBeTruthy()
    expect(screen.getByText(/guesses from what Windows printed/)).toBeTruthy()
  })
})
