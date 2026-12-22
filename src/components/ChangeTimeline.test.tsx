import { composeStories } from "@storybook/react-vite"
import { screen } from "@testing-library/react"
import { describe, expect, it } from "vitest"
import { render } from "@/test/render"
import * as stories from "./ChangeTimeline.stories"

const { Default, Empty } = composeStories(stories)

describe("ChangeTimeline", () => {
  it("labels each kind and uses the tweak's plain name for Lathe's own changes", () => {
    render(<Default />)
    expect(screen.getByText("Graphics driver")).toBeTruthy()
    expect(screen.getByText("Changed: Hardware-accelerated GPU scheduling")).toBeTruthy()
  })
  it("says when a row was found between two scans", () => {
    render(<Default />)
    expect(screen.getAllByText("Found between two scans, so the exact time is not known.").length).toBe(3)
  })
  it("has a plain empty state", () => {
    render(<Empty />)
    expect(screen.getByText(/Nothing recorded yet/)).toBeTruthy()
  })
})
