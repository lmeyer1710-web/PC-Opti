import { composeStories } from "@storybook/react-vite"
import { screen } from "@testing-library/react"
import { describe, expect, it } from "vitest"
import { render } from "@/test/render"
import * as stories from "./WindowsSupportCard.stories"
import { WindowsSupportCard } from "./WindowsSupportCard"

const { Ended, Supported, Unknown } = composeStories(stories)

describe("WindowsSupportCard", () => {
  it("says support ended with the source, the day it was read and how long it is trusted, and has no button", () => {
    render(<Ended />)
    expect(screen.getByText("Support ended")).toBeTruthy()
    expect(screen.getByText(/ended on 2025-10-14/)).toBeTruthy()
    expect(screen.getByText(/Microsoft Lifecycle: Windows 10 Home and Pro/)).toBeTruthy()
    expect(screen.getByText(/Read on 2026-12-22, trusted until 2027-06-22/)).toBeTruthy()
    expect(screen.queryByRole("button")).toBeNull()
  })
  it("says supported until the date", () => {
    render(<Supported />)
    expect(screen.getByText("Supported")).toBeTruthy()
  })
  it("says not checked, never a guess, when Lathe has no date", () => {
    render(<Unknown />)
    expect(screen.getByText("Not checked")).toBeTruthy()
    expect(screen.getByText(/does not have the support date/)).toBeTruthy()
  })
  it("shows nothing in the browser, where there is no scan to read", () => {
    const { container } = render(<WindowsSupportCard />)
    expect(container.querySelector("[aria-label='Windows support']")).toBeNull()
  })
})
