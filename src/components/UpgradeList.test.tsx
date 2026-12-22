import { composeStories } from "@storybook/react-vite"
import { fireEvent, screen } from "@testing-library/react"
import { describe, expect, it, vi } from "vitest"
import { render } from "@/test/render"
import * as stories from "./UpgradeList.stories"

const { Default, Empty } = composeStories(stories)

describe("UpgradeList", () => {
  it("shows each game's files with versions", () => {
    render(<Default />)
    expect(screen.getByText("DLSS 3.5.10")).toBeTruthy()
    expect(screen.getByText("FSR 2.0.1")).toBeTruthy()
  })
  it("leaves online games alone: no button, only the reason", () => {
    render(<Default />)
    expect(screen.getByText("Online game, left alone")).toBeTruthy()
    expect(screen.getAllByRole("button", { name: /Preview/ }).length).toBe(1)
  })
  it("opens the preview for a game that has an offer", () => {
    const onPreview = vi.fn()
    render(<Default onPreview={onPreview} />)
    fireEvent.click(screen.getByRole("button", { name: "Preview" }))
    expect(onPreview.mock.calls[0][0].name).toBe("Cyberpunk 2077")
  })
  it("says when nothing was found", () => {
    render(<Empty />)
    expect(screen.getByText(/No games with upscaler files/)).toBeTruthy()
  })
})
