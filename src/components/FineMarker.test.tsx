import { composeStories } from "@storybook/react-vite"
import { fireEvent, screen } from "@testing-library/react"
import { describe, expect, it, vi } from "vitest"
import { render } from "@/test/render"
import * as stories from "./FineMarker.stories"

const { NothingMarked, Marked, NothingChanged, NoScansYet } = composeStories(stories)

describe("FineMarker", () => {
  it("explains what to do when there are no scans yet", () => {
    render(<NoScansYet />)
    expect(screen.getByText(/No scans yet/)).toBeTruthy()
  })
  it("cannot be marked until a scan is picked", () => {
    render(<NothingMarked />)
    expect((screen.getByRole("button", { name: "This was fine" }) as HTMLButtonElement).disabled).toBe(true)
  })
  it("lists what changed since the marked scan and can be cleared", () => {
    const onClear = vi.fn()
    render(<Marked onClear={onClear} />)
    expect(screen.getByText(/Marked as fine/)).toBeTruthy()
    expect(screen.getByText("Graphics driver updated")).toBeTruthy()
    fireEvent.click(screen.getByRole("button", { name: "Clear" }))
    expect(onClear).toHaveBeenCalled()
  })
  it("says so when nothing changed", () => {
    render(<NothingChanged />)
    expect(screen.getByText("Nothing has changed since then.")).toBeTruthy()
  })
})
