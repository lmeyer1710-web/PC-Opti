import { fireEvent, screen, waitFor } from "@testing-library/react"
import { describe, expect, it, vi } from "vitest"
import { render } from "@/test/render"
import { FeedbackList, type FeedbackEntry } from "./FeedbackList"

const entries: FeedbackEntry[] = [
  { rule: "crash.no-evidence", severity: "warn", at: "2026-12-23 04:00:00", reason: "Turned off on purpose", evidence: [] },
  { rule: "disk.health", severity: "problem", at: "2026-12-23 04:05:00", reason: "Drive is fine", evidence: [] },
]

describe("FeedbackList", () => {
  it("shows nothing when there is nothing", () => {
    render(<FeedbackList entries={[]} onRemove={vi.fn()} getText={vi.fn()} />)
    expect(screen.queryByText("What you reported")).toBeNull()
  })
  it("lists each report and removes the one clicked by its position", async () => {
    const onRemove = vi.fn(async () => {})
    render(<FeedbackList entries={entries} onRemove={onRemove} getText={vi.fn()} />)
    expect(screen.getByText("Drive is fine")).toBeTruthy()
    fireEvent.click(screen.getByRole("button", { name: "Remove report: Drive is fine" }))
    await waitFor(() => expect(onRemove).toHaveBeenCalledWith(1))
  })
  it("shows the export text to read first", async () => {
    render(<FeedbackList entries={entries} onRemove={vi.fn()} getText={async () => "{\"entries\":2}"} />)
    fireEvent.click(screen.getByRole("button", { name: "Show as text" }))
    await waitFor(() => expect(screen.getByLabelText("Reported findings as text").textContent).toBe("{\"entries\":2}"))
  })
  it("says what failed", async () => {
    render(<FeedbackList entries={entries} onRemove={async () => { throw new Error("Could not save the list.") }} getText={vi.fn()} />)
    fireEvent.click(screen.getByRole("button", { name: "Remove report: Drive is fine" }))
    await waitFor(() => expect(screen.getByRole("alert").textContent).toContain("Could not save"))
  })
})
