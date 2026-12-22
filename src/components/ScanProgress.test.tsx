import { composeStories } from "@storybook/react-vite"
import { fireEvent, screen } from "@testing-library/react"
import { describe, expect, it, vi } from "vitest"
import { render } from "@/test/render"
import * as stories from "./ScanProgress.stories"

const { Midway, WaitingForYou } = composeStories(stories)

describe("ScanProgress", () => {
  it("marks finished steps, the current one, and leaves later ones blank", () => {
    render(<Midway />)
    expect(screen.getAllByText("Done")).toHaveLength(2)
    expect(screen.getAllByText("Working on it")).toHaveLength(1)
  })
  it("says when it is waiting for the person", () => {
    render(<WaitingForYou />)
    expect(screen.getByText("Waiting for you")).toBeTruthy()
  })
  it("can be cancelled", () => {
    const onCancel = vi.fn()
    render(<Midway onCancel={onCancel} />)
    fireEvent.click(screen.getByRole("button", { name: "Cancel" }))
    expect(onCancel).toHaveBeenCalled()
  })
})
