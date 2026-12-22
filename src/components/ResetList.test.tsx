import { composeStories } from "@storybook/react-vite"
import { fireEvent, screen } from "@testing-library/react"
import { describe, expect, it, vi } from "vitest"
import { render } from "@/test/render"
import * as stories from "./ResetList.stories"

const { Default, AllHold } = composeStories(stories)

describe("ResetList", () => {
  it("says what the setting is now and what Windows did", () => {
    render(<Default />)
    expect(screen.getByText(/It is Off now/)).toBeTruthy()
    expect(screen.getByText(/Windows changed after you set it: Windows update KB5034765/)).toBeTruthy()
  })
  it("never reapplies on its own: the button only asks", () => {
    const onReapply = vi.fn()
    render(<Default onReapply={onReapply} />)
    fireEvent.click(screen.getByRole("button", { name: "Reapply" }))
    expect(onReapply).toHaveBeenCalledWith("hags")
  })
  it("has a plain state when everything holds", () => {
    render(<AllHold />)
    expect(screen.getByText(/still as it set them/)).toBeTruthy()
  })
})
