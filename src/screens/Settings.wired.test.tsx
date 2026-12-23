import { fireEvent, screen, waitFor } from "@testing-library/react"
import { afterEach, describe, expect, it, vi } from "vitest"
import { render } from "@/test/render"
import { api } from "@/lib/api"
import { getTempUnit, setTempUnit } from "@/lib/units"
import { SettingsScreen } from "./Settings"
import { Overview } from "./Overview"

afterEach(() => { window.localStorage.clear(); setTempUnit("C"); vi.restoreAllMocks() })

// A switch that does nothing is worse than no switch. Every toggle and choice on this screen must change something
// that outlasts the click: a saved setting, or its own call. Controls built later fail this test until they are wired.
describe("Settings controls are all wired", () => {
  it("every switch and choice saves something when it is used", async () => {
    const save = vi.spyOn(api, "saveSettings").mockResolvedValue(undefined)
    render(<SettingsScreen />)
    await screen.findByText("Game watcher")
    const switches = screen.getAllByRole("switch") as HTMLInputElement[]
    expect(switches.length).toBeGreaterThan(0)
    const own = new Set(["motion"]) // the animations switch keeps its own preference
    for (const sw of switches.filter((x) => !own.has(x.id))) {
      save.mockClear()
      fireEvent.click(sw)
      await waitFor(() => expect(save, `switch "${sw.id}" saved nothing`).toHaveBeenCalled(), { timeout: 1500 })
    }
    save.mockClear()
    fireEvent.click(screen.getByRole("radio", { name: "°F" }))
    await waitFor(() => expect(save).toHaveBeenCalledWith(expect.objectContaining({ tempUnit: "F" })), { timeout: 1500 })
  })

  it("does not offer controls that are not built yet", async () => {
    render(<SettingsScreen />)
    await screen.findByText("Game watcher")
    expect(screen.queryByText("Start with Windows")).toBeNull()
    expect(screen.queryByText("Restore point before changes")).toBeNull()
  })
})

describe("temperature unit and sensor refresh", () => {
  it("the choice is kept across a restart and Overview shows it", async () => {
    setTempUnit("F")
    expect(window.localStorage.getItem("pcopti.tempUnit")).toBe("F")
    expect(getTempUnit()).toBe("F")
    render(<Overview />)
    expect(await screen.findByText("CPU temperature")).toBeTruthy()
    expect(document.body.textContent).toMatch(/°F/)
    expect(document.body.textContent).not.toMatch(/°C/)
  })

  it("a saved refresh rate is read back, and a bad stored value falls back to 1000", async () => {
    window.localStorage.setItem("pcopti.refreshMs", "2000")
    vi.resetModules()
    expect((await import("@/lib/units")).savedRefreshMs()).toBe(2000)
    window.localStorage.setItem("pcopti.refreshMs", "7")
    expect((await import("@/lib/units")).savedRefreshMs()).toBe(1000)
  })
})
