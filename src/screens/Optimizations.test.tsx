import { fireEvent, screen } from "@testing-library/react"
import { describe, expect, it } from "vitest"
import { render } from "@/test/render"
import { Optimizations } from "./Optimizations"

describe("Optimizations", () => {
  it("shows what each tweak does without opening it", async () => {
    render(<Optimizations />)
    expect(await screen.findByText("Game Mode on")).toBeTruthy()
    expect(document.body.textContent).toContain("Select tweaks to apply")
  })
  it("offers one primary Apply button, in a bar, once something is selected", async () => {
    render(<Optimizations />)
    await screen.findByText("Game Mode on")
    expect(screen.queryByRole("button", { name: /^Apply \d+ selected$/ })).toBeNull()
    fireEvent.click(screen.getByLabelText("Select Game Mode on"))
    expect(screen.getAllByRole("button", { name: /^Apply 1 selected$/ }).length).toBe(1)
  })
  it("shows tweaks without evidence as advice, with no checkbox", async () => {
    render(<Optimizations />)
    await screen.findByText("Game Mode on")
    expect(screen.queryByLabelText("Select Power throttling off")).toBeNull()
    expect(document.body.textContent).toContain("Advice only, no change")
    expect(document.body.textContent).toContain("Low Latency Mode")
  })
  it("no longer lists the removed tweaks or the unmeasured claims", async () => {
    render(<Optimizations />)
    await screen.findByText("Game Mode on")
    for (const gone of ["Prefer maximum performance", "dlssg-to-fsr3", "X3D cache-CCD pinning", "Connected User Experiences", "31 ms faster", "boost clocks"]) {
      expect(document.body.textContent).not.toContain(gone)
    }
  })
})
