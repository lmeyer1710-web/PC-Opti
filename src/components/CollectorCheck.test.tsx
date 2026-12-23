import { fireEvent, screen, waitFor } from "@testing-library/react"
import { describe, expect, it, vi } from "vitest"
import { render } from "@/test/render"
import { CollectorCheck, type SelfTest } from "./CollectorCheck"

const result: SelfTest = {
  steps: [
    { id: "system", result: "worked", state: "ok", ms: 120, factsExpected: 4, factsRead: 4, note: null },
    { id: "events", result: "not measured", state: "timeout", ms: 9000, factsExpected: 10, factsRead: 2, note: "Took too long" },
    { id: "disk", result: "error", state: "error", ms: 5, factsExpected: 3, factsRead: 0, note: "Access denied" },
  ],
  totalMs: 9125, worked: 1, notMeasured: 1, errors: 1, text: "Collector check\nsystem worked",
}

describe("CollectorCheck", () => {
  it("shows nothing until asked, then each step and a summary that says not measured is not fine", async () => {
    const run = vi.fn(async () => result)
    render(<CollectorCheck run={run} />)
    expect(run).not.toHaveBeenCalled()
    fireEvent.click(screen.getByRole("button", { name: "Run the check" }))
    await waitFor(() => expect(screen.getByRole("status").textContent).toContain("1 worked, 1 not measured, 1 failed"))
    expect(screen.getByRole("status").textContent).toContain("never counted as fine")
    expect(screen.getByText("events")).toBeTruthy()
    expect(screen.getByText(/2 of 10 read/)).toBeTruthy()
    expect(screen.getByRole("button", { name: "Run the check again" })).toBeTruthy()
  })
  it("says what went wrong and shows no table", async () => {
    render(<CollectorCheck run={async () => { throw new Error("A scan is already running.") }} />)
    fireEvent.click(screen.getByRole("button", { name: "Run the check" }))
    await waitFor(() => expect(screen.getByRole("alert").textContent).toContain("already running"))
    expect(screen.queryByRole("table")).toBeNull()
  })
})
