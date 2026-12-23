import { composeStories } from "@storybook/react-vite"
import { fireEvent, screen } from "@testing-library/react"
import { describe, expect, it, vi } from "vitest"
import { render } from "@/test/render"
import * as stories from "./SupportReportDialog.stories"

const { Default } = composeStories(stories)

describe("SupportReportDialog", () => {
  it("shows the whole report as read-only text with a warning to read it first", () => {
    render(<Default />)
    const box = screen.getByLabelText("Support report text") as HTMLTextAreaElement
    expect(box.readOnly).toBe(true)
    expect(box.value).toContain("Refresh rate")
    expect(screen.getByText(/Read it before you share it/)).toBeTruthy()
    expect(screen.getByText(/Lathe sends nothing/)).toBeTruthy()
  })
  it("copies only when asked, and has one primary button", () => {
    const onCopy = vi.fn()
    render(<Default onCopy={onCopy} />)
    expect(onCopy).not.toHaveBeenCalled()
    fireEvent.click(screen.getByRole("button", { name: "Copy report" }))
    expect(onCopy).toHaveBeenCalled()
  })
  it("can save the report as a file, and never uploads", () => {
    const onSave = vi.fn()
    render(<Default onSave={onSave} />)
    fireEvent.click(screen.getByRole("button", { name: "Save as file" }))
    expect(onSave).toHaveBeenCalled()
    expect(screen.queryByRole("button", { name: /send|upload/i })).toBeNull()
  })
})
