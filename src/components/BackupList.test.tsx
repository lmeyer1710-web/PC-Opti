import { composeStories } from "@storybook/react-vite"
import { fireEvent, screen } from "@testing-library/react"
import { describe, expect, it, vi } from "vitest"
import { render } from "@/test/render"
import * as stories from "./BackupList.stories"

const { Default, Empty } = composeStories(stories)

describe("BackupList", () => {
  it("offers Restore only where the file is still the one Lathe wrote", () => {
    const onRestore = vi.fn()
    render(<Default onRestore={onRestore} />)
    expect(screen.getAllByRole("button", { name: "Restore" }).length).toBe(1)
    expect(screen.getByText(/The game updated this file since/)).toBeTruthy()
    fireEvent.click(screen.getByRole("button", { name: "Restore" }))
    expect(onRestore).toHaveBeenCalledWith("b1")
  })
  it("has a plain empty state", () => {
    render(<Empty />)
    expect(screen.getByText(/Nothing replaced yet/)).toBeTruthy()
  })
})
