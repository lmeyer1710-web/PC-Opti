import { composeStories } from "@storybook/react-vite"
import { screen } from "@testing-library/react"
import { describe, expect, it } from "vitest"
import { render } from "@/test/render"
import * as stories from "./Metric.stories"

const { Temperature, BetterThanBaseline, FewerStutters } = composeStories(stories)

describe("Metric", () => {
  it("rounds to the given decimals and shows the unit after the number", () => {
    render(<Temperature />)
    expect(screen.getByText("61")).toBeTruthy()
    expect(screen.getByText("°C")).toBeTruthy()
    expect(screen.getByText("CPU temperature")).toBeTruthy()
  })
  it("puts the label after the value, never above it", () => {
    const { container } = render(<Temperature />)
    const text = container.textContent ?? ""
    expect(text.indexOf("61")).toBeLessThan(text.indexOf("CPU temperature"))
  })
  it("shows a diff against the baseline", () => {
    render(<BetterThanBaseline />)
    expect(screen.getByText(/\+18%/)).toBeTruthy()
  })
  it("treats a drop as the improvement when lower is better", () => {
    const { container } = render(<FewerStutters />)
    expect(container.querySelector("[data-positive], [data-direction]")).toBeTruthy()
  })
})
