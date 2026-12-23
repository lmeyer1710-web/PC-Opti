import { fireEvent, screen, waitFor } from "@testing-library/react"
import { afterEach, describe, expect, it, vi } from "vitest"
import { render } from "@/test/render"
import { api } from "@/lib/api"
import { SettingsScreen } from "./Settings"

afterEach(() => { delete (window as unknown as Record<string, unknown>).__TAURI_INTERNALS__; vi.restoreAllMocks() })

describe("Settings automatic-fix controls", () => {
  it("are shown in the browser sample", async () => {
    render(<SettingsScreen />)
    expect(await screen.findByText("Automatic fixes")).toBeTruthy()
    expect(screen.getByText("Settings Lathe leaves alone")).toBeTruthy()
  })

  it("are shown in the desktop app and use the saved choice from the app", async () => {
    const base = await api.getSettings()
    ;(window as unknown as Record<string, unknown>).__TAURI_INTERNALS__ = {}
    vi.spyOn(api, "getSettings").mockResolvedValue(base)
    vi.spyOn(api, "getUpdateStatus").mockResolvedValue({ current: "0.7.0", canInstall: false, message: "" } as never)
    vi.spyOn(api, "getClaudeKeyStatus").mockResolvedValue(false)
    vi.spyOn(api, "getScanLevel").mockResolvedValue("ask")
    const save = vi.spyOn(api, "setScanLevel").mockResolvedValue(undefined)
    render(<SettingsScreen />)
    expect(await screen.findByText("Automatic fixes")).toBeTruthy()
    expect(screen.getByText("Settings Lathe leaves alone")).toBeTruthy()
    await waitFor(() => expect((screen.getByLabelText("Automatic fixes") as HTMLSelectElement).value).toBe("ask"))
    fireEvent.change(screen.getByLabelText("Automatic fixes"), { target: { value: "off" } })
    expect(save).toHaveBeenCalledWith("off")
  })
})

describe("Settings automatic-fix level while loading and on failure", () => {
  const desktop = async () => {
    const base = await api.getSettings()
    ;(window as unknown as Record<string, unknown>).__TAURI_INTERNALS__ = {}
    vi.spyOn(api, "getSettings").mockResolvedValue(base)
    vi.spyOn(api, "getUpdateStatus").mockResolvedValue({ current: "0.7.0", canInstall: false, message: "" } as never)
    vi.spyOn(api, "getClaudeKeyStatus").mockResolvedValue(false)
  }
  it("is disabled and shows no choice until the saved level is known", async () => {
    await desktop()
    vi.spyOn(api, "getScanLevel").mockReturnValue(new Promise(() => undefined))
    render(<SettingsScreen />)
    const select = (await screen.findByLabelText("Automatic fixes")) as HTMLSelectElement
    expect(select.disabled).toBe(true)
    expect(select.value).not.toBe("auto")
  })
  it("shows Ask first when the saved level cannot be read", async () => {
    await desktop()
    vi.spyOn(api, "getScanLevel").mockRejectedValue(new Error("unreadable"))
    render(<SettingsScreen />)
    await waitFor(() => expect((screen.getByLabelText("Automatic fixes") as HTMLSelectElement).value).toBe("ask"))
    expect((screen.getByLabelText("Automatic fixes") as HTMLSelectElement).disabled).toBe(false)
  })
})

describe("Settings sections", () => {
  it("groups the rows under Scanning, Updates and This PC", async () => {
    render(<SettingsScreen />)
    for (const t of ["Scanning", "Updates", "This PC"]) expect(await screen.findByText(t)).toBeTruthy()
  })
})

describe("Settings: what Lathe uses", () => {
  it("shows the memory, the CPU share and the budget", async () => {
    vi.spyOn(api, "getSelfCost").mockResolvedValue({ processes: 5, memoryMb: 230, cpuPercent: 0.6, memoryBudgetMb: 600, cpuBudgetPercent: 2, overBudget: false })
    render(<SettingsScreen />)
    expect(await screen.findByText("230 MB · 0.6% CPU")).toBeTruthy()
    expect(screen.getByText(/5 processes. Memory is an upper estimate.*Budget while idle: 600 MB and 2% of one core/)).toBeTruthy()
    expect(screen.queryByText(/Sample, not measured/)).toBeNull()
  })

  it("labels the browser sample as not measured", async () => {
    render(<SettingsScreen />)
    expect(await screen.findByText(/Sample, not measured/)).toBeTruthy()
  })

  it("says measuring until there are two readings", async () => {
    vi.spyOn(api, "getSelfCost").mockResolvedValue({ processes: 3, memoryMb: 150, cpuPercent: null, memoryBudgetMb: 600, cpuBudgetPercent: 2, overBudget: false })
    render(<SettingsScreen />)
    expect(await screen.findByText("150 MB · measuring")).toBeTruthy()
  })
})

describe("Reset Lathe's settings", () => {
  it("asks first, says Windows is not touched, and Cancel changes nothing", async () => {
    const { setTempUnit, getTempUnit } = await import("@/lib/units")
    setTempUnit("F")
    render(<SettingsScreen />)
    fireEvent.click(await screen.findByRole("button", { name: "Reset to defaults" }))
    expect(await screen.findByText(/Nothing in Windows is changed/)).toBeTruthy()
    fireEvent.click(screen.getByRole("button", { name: "Cancel" }))
    expect(getTempUnit()).toBe("F")
    setTempUnit("C")
  })
  it("puts the unit, refresh and animations back, and leaves the Windows-facing switches alone", async () => {
    const { setTempUnit, saveRefreshMs, getTempUnit, savedRefreshMs } = await import("@/lib/units")
    const { getMotionSetting, setMotionSetting } = await import("@/lib/motion")
    setTempUnit("F"); saveRefreshMs(3000); setMotionSetting(false)
    const before = await api.getSettings()
    render(<SettingsScreen />)
    fireEvent.click(await screen.findByRole("button", { name: "Reset to defaults" }))
    fireEvent.click(await screen.findByRole("button", { name: "Reset settings" }))
    await waitFor(() => expect(getTempUnit()).toBe("C"))
    expect(savedRefreshMs()).toBe(1000)
    expect(getMotionSetting()).toBe(true)
    const after = await api.getSettings()
    expect([after.startWithWindows, after.gameWatcher, after.autoUpdate]).toEqual([before.startWithWindows, before.gameWatcher, before.autoUpdate])
    expect(after.restorePointFirst).toBe(true)
  })
  it("says so when the reset fails, and changes no display choice", async () => {
    const { setTempUnit, getTempUnit } = await import("@/lib/units")
    setTempUnit("F")
    vi.spyOn(api, "resetLatheSettings").mockRejectedValue(new Error("The settings file is from a newer Lathe, so it was left as it is."))
    render(<SettingsScreen />)
    fireEvent.click(await screen.findByRole("button", { name: "Reset to defaults" }))
    fireEvent.click(await screen.findByRole("button", { name: "Reset settings" }))
    expect(await screen.findByText(/newer Lathe/)).toBeTruthy()
    expect(getTempUnit()).toBe("F")
    setTempUnit("C")
  })
})
