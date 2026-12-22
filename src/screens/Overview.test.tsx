import { fireEvent, screen } from "@testing-library/react"
import { describe, expect, it } from "vitest"
import { render } from "@/test/render"
import { Overview } from "./Overview"

describe("Home", () => {
  it("answers is my PC ok, what needs me, with one primary button", async () => {
    const { container } = render(<Overview />)
    expect(await screen.findByText(/worth a look\.|Nothing needs fixing right now\./)).toBeTruthy()
    expect(await screen.findByText("Needs a look")).toBeTruthy()
    expect(screen.getAllByRole("button", { name: /^View:/ }).length).toBeLessThanOrEqual(4)
    // The one filled button is the best next action; quick actions are plain buttons.
    const primary = [...container.querySelectorAll(".mantine-Button-root:not([data-variant])")]
    expect(primary).toHaveLength(1)
    expect(primary[0].textContent).toMatch(/Fix in Health check|Open Optimizations|Run health check/)
  })
  it("keeps the graph behind Show graph while the numbers stay visible", async () => {
    render(<Overview />)
    expect(await screen.findByText("CPU temperature")).toBeTruthy()
    expect(screen.queryByText("Hide graph")).toBeNull()
    fireEvent.click(screen.getByRole("button", { name: "Show graph" }))
    expect(screen.getByRole("button", { name: "Hide graph" })).toBeTruthy()
  })
  it("offers the quick actions and the games", async () => {
    render(<Overview />)
    expect(await screen.findByRole("button", { name: "Create restore point" })).toBeTruthy()
    expect(screen.getByRole("button", { name: "Run health check" })).toBeTruthy()
    expect(await screen.findByText("Your games")).toBeTruthy()
  })

  it("lists the last changes with a link to all of them", async () => {
    render(<Overview />)
    expect(await screen.findByText("Recent changes")).toBeTruthy()
    expect(screen.getAllByText("18 Dec, 02:10").length).toBe(3)
    expect(screen.getByText("All changes and restore points")).toBeTruthy()
  })
})
