import { composeStories } from "@storybook/react-vite"
import { screen } from "@testing-library/react"
import { describe, expect, it } from "vitest"
import { render } from "@/test/render"
import * as stories from "./ScanBadges.stories"

const { Findings, Opinions, Verdicts } = composeStories(stories)

describe("Scan badges", () => {
  it("names each state of a rule finding in plain words", () => {
    render(<Findings />)
    for (const w of ["Problem", "Worth fixing", "Fixed for you", "Fixed", "Put back", "Waiting"]) expect(screen.getByText(w)).toBeTruthy()
  })
  it("marks Claude's opinion differently from a finding: outlined, with its confidence", () => {
    const { container } = render(<Opinions />)
    expect(screen.getByText("Claude: likely")).toBeTruthy()
    expect(screen.getByText("Claude: possible")).toBeTruthy()
    expect(container.querySelectorAll("[data-variant=outline]").length).toBe(2)
    expect(container.querySelectorAll("[data-variant=dot]").length).toBe(0)
  })
  it("says whether a fix worked", () => {
    render(<Verdicts />)
    for (const w of ["Fixed", "No change", "Too early to tell"]) expect(screen.getByText(w)).toBeTruthy()
  })
})
