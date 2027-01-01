import { composeStories } from "@storybook/react-vite"
import { fireEvent, screen } from "@testing-library/react"
import { describe, expect, it, vi } from "vitest"
import { render } from "@/test/render"
import * as stories from "./GamesStrip.stories"

const { Recent, NoGames } = composeStories(stories)

describe("GamesStrip", () => {
  it("shows each game with a status line and opens it on click", () => {
    // Dates in the stories are from December 2026, shown without a year only while that is the current year.
    vi.useFakeTimers({ toFake: ["Date"] })
    vi.setSystemTime(new Date("2026-12-31T12:00:00Z"))
    const onOpen = vi.fn()
    render(<Recent onOpen={onOpen} />)
    expect(screen.getByText("Profile on · played 17 Dec")).toBeTruthy()
    expect(screen.getByText("No profile")).toBeTruthy()
    fireEvent.click(screen.getByRole("button", { name: "Open Helldivers 2" }))
    expect(onOpen).toHaveBeenCalledWith(expect.objectContaining({ name: "Helldivers 2" }))
    vi.useRealTimers()
  })
  it("renders nothing without games", () => {
    render(<NoGames />)
    expect(screen.queryAllByRole("button")).toHaveLength(0)
  })
})
