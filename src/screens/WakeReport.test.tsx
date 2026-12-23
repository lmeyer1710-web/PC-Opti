import { describe, expect, it } from "vitest"
import { fireEvent, render, screen } from "@testing-library/react"
import { MantineProvider } from "@mantine/core"
import { WakeReport } from "./WakeReport"

describe("WakeReport", () => {
  it("reads nothing until asked, then shows the raw answer next to a labelled guess", async () => {
    render(<MantineProvider><WakeReport /></MantineProvider>)
    expect(screen.queryByText("powercfg /lastwake")).toBeNull()
    fireEvent.click(screen.getByRole("button", { name: "Check now" }))
    expect(await screen.findByText("powercfg /lastwake")).toBeTruthy()
    expect(screen.getByText(/a guess from the answers below/i)).toBeTruthy()
    expect(screen.getByText(/^Possibly:/)).toBeTruthy()
    expect(screen.getByText(/Sample answer, not your PC/i)).toBeTruthy()
  })
})
