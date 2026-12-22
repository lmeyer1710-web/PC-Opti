import { composeStories } from "@storybook/react-vite"
import { fireEvent, screen } from "@testing-library/react"
import { describe, expect, it, vi } from "vitest"
import { render } from "@/test/render"
import * as stories from "./ScanOptions.stories"

const { Default, AutomaticOff, NoClaudeKey } = composeStories(stories)

describe("ScanOptions", () => {
  it("starts with automatic fixes and Claude on, deep scan off, and one primary button", () => {
    render(<Default />)
    expect((screen.getByLabelText("Fix high-confidence problems automatically") as HTMLInputElement).checked).toBe(true)
    expect((screen.getByLabelText("Ask Claude what's behind the problems") as HTMLInputElement).checked).toBe(true)
    expect((screen.getByLabelText("Check Windows files and drives too") as HTMLInputElement).checked).toBe(false)
    expect(screen.getAllByRole("button", { name: "Start full scan" })).toHaveLength(1)
  })
  it("passes the choices to the scan", () => {
    const onStart = vi.fn()
    render(<Default onStart={onStart} />)
    fireEvent.click(screen.getByText("Wi-Fi drops"))
    fireEvent.click(screen.getByLabelText("Check Windows files and drives too"))
    fireEvent.click(screen.getByRole("button", { name: "Start full scan" }))
    expect(onStart).toHaveBeenCalledWith(expect.objectContaining({ symptoms: ["wifi"], deep: true, ai: true, level: "auto" }))
  })
  it("turns automatic fixes off through the level", () => {
    const onLevelChange = vi.fn()
    render(<Default onLevelChange={onLevelChange} />)
    fireEvent.click(screen.getByLabelText("Fix high-confidence problems automatically"))
    expect(onLevelChange).toHaveBeenCalledWith("ask")
  })
  it("shows the switch off when the level is ask first", () => {
    render(<AutomaticOff />)
    expect((screen.getByLabelText("Fix high-confidence problems automatically") as HTMLInputElement).checked).toBe(false)
  })
  it("cannot ask Claude without a key", () => {
    const onStart = vi.fn()
    render(<NoClaudeKey onStart={onStart} />)
    expect((screen.getByLabelText("Ask Claude what's behind the problems") as HTMLInputElement).disabled).toBe(true)
    fireEvent.click(screen.getByRole("button", { name: "Start full scan" }))
    expect(onStart).toHaveBeenCalledWith(expect.objectContaining({ ai: false }))
  })
  it("hides the automatic-fix level and starts with level off when previewOnly", () => {
    const onStart = vi.fn()
    render(<Default previewOnly onStart={onStart} />)
    expect(screen.queryByLabelText("Fix high-confidence problems automatically")).toBeNull()
    fireEvent.click(screen.getByRole("button", { name: "Start full scan" }))
    expect(onStart).toHaveBeenCalledWith(expect.objectContaining({ level: "off" }))
  })
})
