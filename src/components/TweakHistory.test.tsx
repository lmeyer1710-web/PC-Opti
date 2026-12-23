import { composeStories } from "@storybook/react-vite"
import { fireEvent, screen } from "@testing-library/react"
import { describe, expect, it, vi } from "vitest"
import { render } from "@/test/render"
import { tweakLabel } from "@/lib/tweakHistory"
import * as stories from "./TweakHistory.stories"

const { Default, Empty, ReadOnly } = composeStories(stories)

describe("TweakHistory", () => {
  it("names each change and marks startup and put-back ones", () => {
    render(<Default />)
    expect(screen.getByText("Power throttling")).toBeTruthy()
    expect(screen.getByText("Startup")).toBeTruthy()
    expect(screen.getByText("Partly put back")).toBeTruthy()
    expect(screen.getByText("Put back")).toBeTruthy()
  })
  it("shows what a value was and is when a row is opened", () => {
    render(<Default />)
    fireEvent.click(screen.getByRole("button", { name: /Power throttling/ }))
    expect(screen.getByText("not set")).toBeTruthy()
  })
  it("puts back only the values not yet put back", async () => {
    const onUndo = vi.fn()
    render(<Default onUndo={onUndo} />)
    fireEvent.click(screen.getByRole("button", { name: /Startup/ }))
    fireEvent.click(await screen.findByRole("button", { name: "Put this change back" }))
    expect(onUndo).toHaveBeenCalledWith(["b2"])
  })
  it("offers no button for a change that is fully put back", () => {
    render(<Default />)
    fireEvent.click(screen.getByRole("button", { name: /Game mode/ }))
    expect(screen.queryAllByRole("button", { name: /Put (it|this change) back/ }).length).toBe(0)
  })
  it("is read-only without a handler", () => {
    render(<ReadOnly />)
    fireEvent.click(screen.getByRole("button", { name: /Power throttling/ }))
    expect(screen.queryByRole("button", { name: "Put it back" })).toBeNull()
  })
  it("says so when nothing has changed", () => {
    render(<Empty />)
    expect(screen.getByText("Lathe has not changed anything on this PC yet.")).toBeTruthy()
  })
  it("turns an id into plain words", () => {
    expect(tweakLabel("game-mode")).toBe("Game mode")
    expect(tweakLabel("")).toBe("Change")
  })
})
