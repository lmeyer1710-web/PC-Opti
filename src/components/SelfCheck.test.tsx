import { describe, expect, it } from "vitest"
import { screen } from "@testing-library/react"
import { render } from "@/test/render"
import { SelfCheck } from "@/components/SelfCheck"

describe("SelfCheck", () => {
  it("lists facts about Lathe as plain rows, labelled as sample data in the browser", async () => {
    const { container } = render(<SelfCheck />)
    expect(await screen.findByText("Lathe version")).toBeTruthy()
    expect(screen.getByText("Last update check")).toBeTruthy()
    expect(screen.getByText(/Camera: not used/)).toBeTruthy()
    expect(screen.getByText("Sample data, not from this PC")).toBeTruthy()
    expect(container.querySelectorAll("button").length).toBe(0)
  })
  it("never scores or judges", async () => {
    render(<SelfCheck />)
    await screen.findByText("Lathe version")
    expect(document.body.textContent).not.toMatch(/\b(healthy|good|bad|score|problem|warning)\b/i)
  })
})
