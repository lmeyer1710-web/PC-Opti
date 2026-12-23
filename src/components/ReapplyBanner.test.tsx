import { composeStories } from "@storybook/react-vite"
import { fireEvent, screen } from "@testing-library/react"
import { describe, expect, it, vi } from "vitest"
import { render } from "@/test/render"
import * as stories from "./ReapplyBanner.stories"

const { AfterWindowsUpdate, Several, Nothing } = composeStories(stories)

describe("ReapplyBanner", () => {
  it("names the setting and says Windows changed it after the update", () => {
    render(<AfterWindowsUpdate />)
    expect(screen.getByText("A setting Lathe changed was put back")).toBeTruthy()
    expect(screen.getByText(/Hardware GPU scheduling/)).toBeTruthy()
    expect(screen.getByText(/Windows changed after you set it/)).toBeTruthy()
  })
  it("counts several and shows the first three names", () => {
    render(<Several />)
    expect(screen.getByText("4 settings Lathe changed were put back")).toBeTruthy()
    expect(screen.getByText(/Hardware GPU scheduling, Game Mode, Power plan and 1 more/)).toBeTruthy()
  })
  it("reapplies nothing itself: it only opens the list", () => {
    const onReview = vi.fn()
    render(<AfterWindowsUpdate onReview={onReview} />)
    expect(screen.queryByRole("button", { name: /^Reapply$/ })).toBeNull()
    fireEvent.click(screen.getByRole("button", { name: "Review and reapply" }))
    expect(onReview).toHaveBeenCalledOnce()
  })
  it("shows nothing when every setting still holds", () => {
    const { container } = render(<Nothing />)
    expect(container.querySelector("[role=alert]")).toBeNull()
  })
})
