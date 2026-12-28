import { fireEvent, screen, waitFor } from "@testing-library/react"
import { afterEach, describe, expect, it, vi } from "vitest"
import { render } from "@/test/render"
import { api, type FanStatus } from "@/lib/api"
import { Fans } from "./Fans"

const readyStatus: FanStatus = {
  admin: true, library: true, pawnIO: true, testRunning: false, progress: "", error: "",
  service: { installed: false, running: false, cpu: null, gpu: null, fans: [] }, plan: null,
}

describe("Fans", () => {
  afterEach(() => vi.restoreAllMocks())

  it("says what setup installs before asking to install it", async () => {
    render(<Fans />)
    expect(await screen.findByText("What setup installs")).toBeTruthy()
    expect(screen.getByText(/LibreHardwareMonitor, from NuGet/)).toBeTruthy()
    expect(screen.getByText(/PawnIO, installed through winget or from its GitHub release, with its signature checked/)).toBeTruthy()
    expect(screen.getByRole("button", { name: "Set up fan control" })).toBeTruthy()
  })

  it("opens Block City without starting a fan test or changing fan setup", async () => {
    const openGame = vi.spyOn(api, "openStressWindow").mockResolvedValue()
    const startTest = vi.spyOn(api, "fanStartTest").mockResolvedValue()
    render(<Fans />)

    fireEvent.click(await screen.findByRole("button", { name: "Play Block City" }))

    await waitFor(() => expect(openGame).toHaveBeenCalledOnce())
    expect(startTest).not.toHaveBeenCalled()
    expect(screen.getByRole("button", { name: "Set up fan control" })).toBeTruthy()
  })

  it("accepts 0–100°C fan targets without treating zero as the default", async () => {
    vi.spyOn(api, "fanStatus").mockResolvedValue(readyStatus)
    const startTest = vi.spyOn(api, "fanStartTest").mockResolvedValue()
    render(<Fans />)

    const cpuTarget = await screen.findByLabelText("CPU target")
    const gpuTarget = screen.getByLabelText("GPU target")

    fireEvent.change(cpuTarget, { target: { value: "0" } })
    fireEvent.change(gpuTarget, { target: { value: "100" } })
    fireEvent.click(screen.getByRole("button", { name: "Start fan test" }))
    fireEvent.click(await screen.findByRole("button", { name: "Start test" }))

    await waitFor(() => expect(startTest).toHaveBeenCalledWith({ load: "cpu", cpuTarget: 0, gpuTarget: 100 }))
  })
})
