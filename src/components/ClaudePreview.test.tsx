import { composeStories } from "@storybook/react-vite"
import { fireEvent, screen } from "@testing-library/react"
import { describe, expect, it, vi } from "vitest"
import { render } from "@/test/render"
import * as stories from "./ClaudePreview.stories"

const { ExactText, ManualSteps } = composeStories(stories)

describe("ClaudePreview", () => {
  it("shows the exact text with aliases, and nothing that looks like a real name or address", () => {
    render(<ExactText />)
    const text = document.body.textContent ?? ""
    expect(text).toContain("network-1")
    expect(text).toContain("Not read: wifi.signal_now")
    expect(text).not.toMatch(/\b\d{1,3}\.\d{1,3}\.\d{1,3}\.\d{1,3}\b|[0-9A-F]{2}(:[0-9A-F]{2}){5}/)
  })
  it("sends or skips Claude", () => {
    const onSend = vi.fn(), onSkip = vi.fn()
    render(<ExactText onSend={onSend} onSkip={onSkip} />)
    fireEvent.click(screen.getByRole("button", { name: "Send" }))
    fireEvent.click(screen.getByRole("button", { name: "Skip Claude" }))
    expect(onSend).toHaveBeenCalled(); expect(onSkip).toHaveBeenCalled()
  })
  it("lists manual steps in order", () => {
    render(<ManualSteps />)
    expect(screen.getByText("Roll back the Wi-Fi driver")).toBeTruthy()
    expect(screen.getAllByRole("listitem")).toHaveLength(4)
  })
})
