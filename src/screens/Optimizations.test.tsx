import { fireEvent, screen } from "@testing-library/react"
import { describe, expect, it } from "vitest"
import { render } from "@/test/render"
import { Optimizations } from "./Optimizations"

describe("Optimizations", () => {
  it("shows what each tweak does without opening it", async () => {
    render(<Optimizations />)
    expect(await screen.findByText("Power throttling off")).toBeTruthy()
    expect(document.body.textContent).toContain("Select tweaks to apply")
  })
  it("offers one primary Apply button, in a bar, once something is selected", async () => {
    render(<Optimizations />)
    await screen.findByText("Power throttling off")
    expect(screen.queryByRole("button", { name: /^Apply \d+ selected$/ })).toBeNull()
    fireEvent.click(screen.getByLabelText("Select Power throttling off"))
    expect(screen.getAllByRole("button", { name: /^Apply 1 selected$/ }).length).toBe(1)
  })
})
