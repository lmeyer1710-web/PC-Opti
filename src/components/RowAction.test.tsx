import { composeStories } from "@storybook/react-vite"
import { fireEvent, screen } from "@testing-library/react"
import { describe, expect, it, vi } from "vitest"
import { render } from "@/test/render"
import * as stories from "./RowAction.stories"

const { Default, Destructive } = composeStories(stories)

describe("RowAction", () => {
  it("is a button that runs its action", () => {
    const onClick = vi.fn()
    render(<Default onClick={onClick} />)
    fireEvent.click(screen.getByRole("button", { name: "Revert" }))
    expect(onClick).toHaveBeenCalledOnce()
  })
  it("never shrinks, so a long message beside it cannot cut its label", () => {
    render(<Default />)
    expect(screen.getByRole("button", { name: "Revert" }).style.flex).toBe("0 0 auto")
  })
  it("renders the destructive variant", () => {
    render(<Destructive />)
    expect(screen.getByRole("button", { name: "Restore" })).toBeTruthy()
  })
})
