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
})
