import { composeStories } from "@storybook/react-vite"
import { fireEvent, screen } from "@testing-library/react"
import { describe, expect, it, vi } from "vitest"
import { render } from "@/test/render"
import * as stories from "./GameUpgradeSection.stories"

const { WithOffer, OnlineGame, NothingFound, WithBackups, Reverted, Sample } = composeStories(stories)

describe("GameUpgradeSection", () => {
  it("shows the files and opens the preview", () => {
    const onPreview = vi.fn()
    render(<WithOffer onPreview={onPreview} />)
    expect(screen.getByText("DLSS 3.5.10")).toBeTruthy()
    fireEvent.click(screen.getByRole("button", { name: "Preview" }))
    expect(onPreview).toHaveBeenCalled()
  })
  it("leaves an online game alone, with no button", () => {
    render(<OnlineGame />)
    expect(screen.getByText("Online game, left alone")).toBeTruthy()
    expect(screen.queryByRole("button", { name: /Preview/ })).toBeNull()
  })
  it("says so when no upscaler files were found", () => {
    render(<NothingFound />)
    expect(screen.getByText(/has not found upscaler files/)).toBeTruthy()
  })
  it("lists this game's replaced files with Restore", () => {
    render(<WithBackups />)
    expect(screen.getAllByRole("button", { name: "Restore" }).length).toBe(1)
  })
  it("labels invented files as sample data", () => {
    render(<Sample />)
    expect(screen.getByText("Sample data, not from this PC")).toBeTruthy()
  })
  it("offers Apply again when a swap was undone, and hands it to the screen to preview", () => {
    const onReapply = vi.fn()
    render(<Reverted onReapply={onReapply} />)
    fireEvent.click(screen.getByRole("button", { name: "Apply again" }))
    expect(onReapply).toHaveBeenCalled()
  })
})
