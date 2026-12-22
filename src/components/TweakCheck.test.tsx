import { composeStories } from "@storybook/react-vite"
import { fireEvent, screen } from "@testing-library/react"
import { describe, expect, it } from "vitest"
import { render } from "@/test/render"
import * as stories from "./TweakCheck.stories"

const S = composeStories(stories)

describe("TweakCheck", () => {
  it("names what changed, gives a verdict in words and says when the changes went together", () => {
    render(<S.OneRunEach />)
    expect(screen.getByText("Turned on: Hardware GPU scheduling, High performance power plan")).toBeTruthy()
    expect(screen.getByText("Needs a repeat")).toBeTruthy()
    expect(screen.getByText(/cannot say which one did it/)).toBeTruthy()
  })
  it("offers to record again when one run each cannot tell noise from change", () => {
    render(<S.OneRunEach />)
    fireEvent.click(screen.getByRole("button", { name: "Record again" }))
    expect(S.OneRunEach.args.onRepeat).toHaveBeenCalled()
  })
  it("offers Revert in log only where the change did not help, including a mixed result", () => {
    render(<S.MixedResults />)
    const verdicts = screen.getAllByText(/Better|Worse|Mixed|No measurable change/).map((e) => e.textContent)
    const undo = screen.queryAllByRole("button", { name: "Revert in log" })
    expect(undo.length).toBe(verdicts.filter((v) => v === "No measurable change" || v === "Worse" || v === "Mixed").length)
  })
  it("says the runs are samples and that it is not a promise", () => {
    render(<S.MixedResults />)
    expect(screen.getByText("Sample runs, not measured on this PC")).toBeTruthy()
    expect(screen.getByText(/not a promise of more frames/)).toBeTruthy()
  })
})
