import { fireEvent, screen } from "@testing-library/react"
import { describe, expect, it, vi } from "vitest"
import { render } from "@/test/render"
import { FirstScanGuide } from "./FirstScanGuide"

describe("FirstScanGuide", () => {
  it("answers what is read, what needs admin, what is never sent and what changes", () => {
    render(<FirstScanGuide onStart={vi.fn()} onOptions={vi.fn()} />)
    for (const h of ["What it reads", "What needs administrator rights", "What is never sent", "What changes"]) expect(screen.getByRole("heading", { name: h })).toBeTruthy()
    expect(screen.getByText(/never counts a reading it could not take as fine/)).toBeTruthy()
    expect(screen.getByText(/Nothing changes on a first scan/)).toBeTruthy()
  })
  it("has one primary button, and a link to the options", () => {
    const onStart = vi.fn(); const onOptions = vi.fn()
    render(<FirstScanGuide onStart={onStart} onOptions={onOptions} />)
    expect(screen.getAllByRole("button", { name: "Start the first scan" })).toHaveLength(1)
    fireEvent.click(screen.getByRole("button", { name: "Start the first scan" }))
    fireEvent.click(screen.getByRole("button", { name: "Choose options first" }))
    expect(onStart).toHaveBeenCalledTimes(1)
    expect(onOptions).toHaveBeenCalledTimes(1)
  })
  it("makes no promise about speed or results", () => {
    render(<FirstScanGuide onStart={vi.fn()} onOptions={vi.fn()} />)
    expect(document.body.textContent).not.toMatch(/fps|faster|boost|%/i)
  })
  it("lists what the app says it reads and names what needs admin, without promising the rest", () => {
    const plan = [
      { area: "Drives", reads: "Each drive's own health report and wear counters.", admin: "some" as const, collectors: ["storage"] },
      { area: "Wi-Fi", reads: "The adapter, its driver and drops.", admin: "unverified" as const, collectors: ["wifi.events"] },
    ]
    render(<FirstScanGuide onStart={vi.fn()} onOptions={vi.fn()} plan={plan} />)
    expect(screen.getByText(/Each drive's own health report/)).toBeTruthy()
    expect(screen.getByText(/Drives can only be read in full as an administrator/)).toBeTruthy()
    expect(screen.getByText(/cannot promise that anything else is readable/)).toBeTruthy()
    expect(document.body.textContent).not.toMatch(/fps|faster|boost|%/i)
  })
})
