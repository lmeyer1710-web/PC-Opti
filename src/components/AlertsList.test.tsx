import { fireEvent, screen, waitFor } from "@testing-library/react"
import { describe, expect, it } from "vitest"
import { render } from "@/test/render"
import { AlertsList } from "./AlertsList"

describe("AlertsList", () => {
  it("lists sample alerts, labelled as samples, and dismisses one", async () => {
    render(<AlertsList />)
    expect(await screen.findByText("The system drive is nearly full")).toBeTruthy()
    expect(screen.getByText("Sample data, not from this PC")).toBeTruthy()
    fireEvent.click(screen.getByRole("button", { name: "Dismiss: The system drive is nearly full" }))
    await waitFor(() => expect(screen.queryByText("The system drive is nearly full")).toBeNull())
    expect(screen.getByText("Wi-Fi dropped several times this week")).toBeTruthy()
  })
  it("offers the three snooze lengths", async () => {
    render(<AlertsList />)
    fireEvent.click(await screen.findByRole("button", { name: "Snooze: Wi-Fi dropped several times this week" }))
    expect(await screen.findByText("For an hour")).toBeTruthy()
    expect(screen.getByText("For a day")).toBeTruthy()
    expect(screen.getByText("For a week")).toBeTruthy()
  })
})
