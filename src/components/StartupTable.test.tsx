import { composeStories } from "@storybook/react-vite"
import { fireEvent, screen } from "@testing-library/react"
import { describe, expect, it, vi } from "vitest"
import { render } from "@/test/render"
import * as stories from "./StartupTable.stories"

const { Default, Empty } = composeStories(stories)

describe("StartupTable", () => {
  it("lists each program with a switch, and says impact is not measured", () => {
    render(<Default />)
    expect(screen.getByLabelText("Discord starts with Windows")).toBeTruthy()
    expect(screen.getAllByText("Not measured").length).toBe(5)
  })
  it("sends the switch change to the screen", () => {
    const onToggle = vi.fn()
    render(<Default onToggle={onToggle} />)
    fireEvent.click(screen.getByLabelText("Discord starts with Windows"))
    expect(onToggle).toHaveBeenCalledWith(expect.objectContaining({ id: "run-user:Discord" }), false)
  })
  it("never offers to switch off something Windows needs", () => {
    render(<Default />)
    expect(screen.queryByLabelText("Windows Security notification icon starts with Windows")).toBeNull()
    expect(screen.getByLabelText("Windows Security notification icon is needed by Windows")).toBeTruthy()
  })
  it("filters to what is switched off, and by name", () => {
    render(<Default />)
    fireEvent.click(screen.getByText("Switched off"))
    expect(screen.getByText("OneNote")).toBeTruthy()
    expect(screen.queryByText("Discord")).toBeNull()
    fireEvent.click(screen.getByText("All"))
    fireEvent.change(screen.getByLabelText("Search startup programs"), { target: { value: "steam" } })
    expect(screen.queryByText("Discord")).toBeNull()
    expect(screen.getByText("Steam")).toBeTruthy()
  })
  it("labels sample data in the browser and says so when the list is empty", () => {
    render(<Empty />)
    expect(screen.getByText("Sample data, not from this PC")).toBeTruthy()
    expect(screen.getByText(/Nothing starts with Windows/)).toBeTruthy()
  })
})
