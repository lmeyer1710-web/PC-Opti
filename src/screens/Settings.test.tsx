import { screen, waitFor } from "@testing-library/react"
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

  it("are hidden in the desktop app, where the scan applies nothing", async () => {
    const base = await api.getSettings()
    ;(window as unknown as Record<string, unknown>).__TAURI_INTERNALS__ = {}
    vi.spyOn(api, "getSettings").mockResolvedValue(base)
    vi.spyOn(api, "getUpdateStatus").mockResolvedValue({ current: "0.7.0", canInstall: false, message: "" } as never)
    vi.spyOn(api, "getClaudeKeyStatus").mockResolvedValue(false)
    render(<SettingsScreen />)
    await waitFor(() => expect(screen.getByText("Restore point before changes")).toBeTruthy())
    expect(screen.queryByText("Automatic fixes")).toBeNull()
    expect(screen.queryByText("Settings Lathe leaves alone")).toBeNull()
  })
})

describe("Settings sections", () => {
  it("groups the rows under Scanning, Updates and This PC", async () => {
    render(<SettingsScreen />)
    for (const t of ["Scanning", "Updates", "This PC"]) expect(await screen.findByText(t)).toBeTruthy()
  })
})
