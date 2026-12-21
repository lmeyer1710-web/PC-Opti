import { composeStories } from "@storybook/react-vite"
import { screen } from "@testing-library/react"
import { describe, expect, it } from "vitest"
import { render } from "@/test/render"
import * as stories from "./SettingRow.stories"

const { WithHint, Plain } = composeStories(stories)

describe("SettingRow", () => {
  it("labels its control", () => {
    render(<WithHint />)
    expect(screen.getByLabelText("Game watcher")).toBeTruthy()
    expect(screen.getByText("Applies a game's profile when it starts")).toBeTruthy()
  })
  it("renders no hint when none is given", () => {
    const { container } = render(<Plain />)
    expect(container.querySelectorAll("p, .mantine-Text-root").length).toBe(1)
  })
})
