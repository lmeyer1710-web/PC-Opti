import { composeStories } from "@storybook/react-vite"
import { screen } from "@testing-library/react"
import { describe, expect, it } from "vitest"
import { render } from "@/test/render"
import * as stories from "./DeviceInventory.stories"

const { Default, Sample, NothingRead, NoneFound } = composeStories(stories)

describe("DeviceInventory", () => {
  it("lists model names under each kind", () => {
    render(<Default />)
    expect(screen.getByText("NVIDIA GeForce RTX 4070")).toBeTruthy()
    expect(screen.getByRole("list", { name: "Monitors" }).textContent).toContain("LG 27GL850")
    expect(screen.getByText(/Model names only/)).toBeTruthy()
  })
  it("says a list that could not be read is not the same as none", () => {
    render(<Default />)
    expect(screen.getByText(/did not let Lathe read this list. That is not the same as none./)).toBeTruthy()
  })
  it("says none found only for a list that was read and is empty", () => {
    render(<NoneFound />)
    expect(screen.getByText("None found.")).toBeTruthy()
  })
  it("says so when nothing was read at all", () => {
    render(<NothingRead />)
    expect(screen.getByText(/could not read the list of parts/)).toBeTruthy()
  })
  it("labels invented parts as sample data, and only then", () => {
    render(<Sample />)
    expect(screen.getByText("Sample data, not from this PC")).toBeTruthy()
  })
  it("has no sample badge by default", () => {
    render(<Default />)
    expect(screen.queryByText("Sample data, not from this PC")).toBeNull()
  })
})
