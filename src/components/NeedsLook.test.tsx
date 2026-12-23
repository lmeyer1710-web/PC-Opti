import { composeStories } from "@storybook/react-vite"
import { fireEvent, screen } from "@testing-library/react"
import { describe, expect, it, vi } from "vitest"
import { render } from "@/test/render"
import * as stories from "./NeedsLook.stories"

const { Mixed, MoreThanFit, NothingNeedsYou, NotCheckedYet } = composeStories(stories)

describe("NeedsLook", () => {
  it("lists each thing with its own button and marks severity", () => {
    const onOpen = vi.fn()
    render(<Mixed onOpen={onOpen} />)
    expect(screen.getByText("3 blue screens in 30 days")).toBeTruthy()
    expect(screen.getByLabelText("Problem")).toBeTruthy()
    expect(screen.getAllByLabelText("Worth fixing")).toHaveLength(2)
    fireEvent.click(screen.getByRole("button", { name: "View: Update 0.9.0 is ready" }))
    expect(onOpen).toHaveBeenCalledWith(expect.objectContaining({ id: "update" }))
  })
  it("shows at most four and links to the rest", () => {
    const onAll = vi.fn()
    render(<MoreThanFit onAll={onAll} />)
    expect(screen.getAllByRole("button", { name: /^View:/ })).toHaveLength(4)
    fireEvent.click(screen.getByRole("button", { name: "See all 6 in Health check" }))
    expect(onAll).toHaveBeenCalled()
  })
  it("says nothing needs you, or that nothing has been checked", () => {
    const { unmount } = render(<NothingNeedsYou />)
    expect(screen.getByText("Nothing needs you.")).toBeTruthy()
    unmount()
    render(<NotCheckedYet />)
    expect(screen.getByText("Nothing has been checked yet.")).toBeTruthy()
  })
})
