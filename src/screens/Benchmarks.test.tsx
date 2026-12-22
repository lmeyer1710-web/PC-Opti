import { screen } from "@testing-library/react"
import { describe, expect, it } from "vitest"
import { render } from "@/test/render"
import { Benchmarks } from "./Benchmarks"

describe("Benchmarks", () => {
  it("writes run names with a capital letter", async () => {
    render(<Benchmarks />)
    expect((await screen.findAllByText("Profile on")).length).toBeGreaterThan(0)
    expect(screen.queryByText("profile on")).toBeNull()
  })

  it("says whether each change helped, using the repeat runs to know the noise", async () => {
    render(<Benchmarks />)
    expect(await screen.findByText("Did it help?")).toBeTruthy()
    expect(screen.getByText("Sample runs, not measured on this PC")).toBeTruthy()
    expect(screen.getAllByText(/Needs a repeat|No measurable change|Better|Worse|Mixed/).length).toBeGreaterThan(0)
    expect(screen.getByText(/not a promise of more frames/)).toBeTruthy()
  })
})
