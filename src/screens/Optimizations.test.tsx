import { fireEvent, screen, waitFor, within } from "@testing-library/react"
import { describe, expect, it, vi } from "vitest"
import { api } from "@/lib/api"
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
  it("has a Startup view where switching a program off asks first, then logs it", async () => {
    render(<Optimizations />)
    fireEvent.click(await screen.findByText("Startup"))
    fireEvent.click(await screen.findByLabelText("Discord starts with Windows"))
    expect(await screen.findByText("Switch off Discord at startup")).toBeTruthy()
    fireEvent.click(screen.getByRole("button", { name: "Switch off" }))
    await waitFor(() => expect((screen.getByLabelText("Discord starts with Windows") as HTMLInputElement).checked).toBe(false))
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
  it("says a setting Lathe did not make has nothing to undo, and offers a reset only where the default is known", async () => {
    const reset = vi.spyOn(api, "resetTweakToDefault").mockResolvedValue(1)
    render(<Optimizations />)
    const name = await screen.findByText("Hardware-accelerated GPU scheduling")
    const row = name.closest("tr") as HTMLElement
    await waitFor(() => expect(within(row).getByText("Lathe didn't set this, so there is nothing to undo.")).toBeTruthy())
    expect(within(row).queryByRole("button", { name: "Revert" })).toBeNull()
    fireEvent.click(within(row).getByRole("button", { name: "Reset Hardware-accelerated GPU scheduling to the Windows default" }))
    const dialog = await screen.findByRole("dialog")
    expect(within(dialog).getByText(/GraphicsDrivers\\HwSchMode/)).toBeTruthy()
    expect(within(dialog).queryByText(/Example/)).toBeNull()
    expect(dialog.textContent).not.toMatch(/restored/i)
    fireEvent.click(within(dialog).getByRole("button", { name: "Reset to the Windows default" }))
    await waitFor(() => expect(reset).toHaveBeenCalledWith("hags"))
    reset.mockRestore()
  })
})
