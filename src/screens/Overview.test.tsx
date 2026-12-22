import { screen } from "@testing-library/react"
import { describe, expect, it } from "vitest"
import { render } from "@/test/render"
import { Overview } from "./Overview"

describe("Overview", () => {
  it("lists the last changes with a link to all of them", async () => {
    render(<Overview />)
    expect(await screen.findByText("Last changes")).toBeTruthy()
    expect(screen.getAllByText("18 Dec, 02:10").length).toBe(3)
    expect(screen.getByText("All changes and restore points")).toBeTruthy()
  })
})
