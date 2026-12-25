import { act, fireEvent, screen } from "@testing-library/react"
import { describe, expect, it, vi } from "vitest"
import { render } from "@/test/render"
import { initialState, stressStore, type StressState } from "../state"
import { Hud } from "./Hud"
import { bandOf, BANDS } from "./levels"

const base: StressState = { ...initialState, loading: false, level: 5, auto: true, frameMs: 16.7, mode: "walk", cars: 40, pedestrians: 60, cpuTemp: null, gpuTemp: null }
const yard = { chargesLeft: 6, maxCharges: 8, pieces: 412, bodies: 37, joints: 290, debris: "auto" as const, debrisCap: 300, detail: 2, threads: 1, threadsMax: 1, threadSetting: "auto", render: "native" as const }
const demolition: StressState = { ...base, game: "demolition", demo: yard }

describe("Block City HUD", () => {
  it("shows measured numbers, and says Not available for a sensor it cannot read", () => {
    act(() => stressStore.publish(base))
    render(<Hud />)
    expect(screen.getByText("60 fps")).toBeTruthy()
    expect(screen.getByText("40 and 60")).toBeTruthy()
    expect(screen.getAllByText("Not available").length).toBe(3)
  })
  it("has one primary button, Stop test, which ends the test", () => {
    act(() => stressStore.publish(base))
    const onStop = vi.fn()
    render(<Hud onStop={onStop} />)
    fireEvent.click(screen.getByRole("button", { name: "Stop test" }))
    expect(onStop).toHaveBeenCalled()
    expect(document.querySelectorAll('.mantine-Button-root:not([data-variant])').length).toBe(1)
  })
  it("sends level and auto changes back to the game", () => {
    const setLevel = vi.fn(), setAuto = vi.fn()
    stressStore.controls = { setLevel, setAuto }
    act(() => stressStore.publish(base))
    render(<Hud />)
    fireEvent.click(screen.getByText("Heavy"))
    expect(setLevel).toHaveBeenCalledWith(20)
    fireEvent.click(screen.getByLabelText(/Raise the load by itself/))
    expect(setAuto).toHaveBeenCalledWith(false)
  })
  it("warns before the top of the range, and not at Light", () => {
    act(() => stressStore.publish({ ...base, level: 30 }))
    const { unmount } = render(<Hud />)
    expect(screen.getByText(/pushes the GPU hard/)).toBeTruthy()
    unmount()
    act(() => stressStore.publish({ ...base, level: 3 }))
    render(<Hud />)
    expect(screen.queryByText(/pushes the GPU hard/)).toBeNull()
  })
  it("picks the band a level belongs to", () => {
    expect(bandOf(1).value).toBe("light")
    expect(bandOf(10).value).toBe("medium")
    expect(bandOf(30).value).toBe("max")
    expect(BANDS.map((b) => b.level)).toEqual([...BANDS.map((b) => b.level)].sort((a, b) => a - b))
  })
  it("in demolition, shows charges left first and the yard's numbers, and the toolbar sends its buttons to the game", () => {
    const detonate = vi.fn(), reset = vi.fn(), cycleDebris = vi.fn(), switchGame = vi.fn()
    stressStore.controls = { setLevel: vi.fn(), setAuto: vi.fn(), detonate, reset, cycleDebris, switchGame }
    act(() => stressStore.publish(demolition))
    render(<Hud />)
    const panel = screen.getByLabelText("Demolition")
    expect(panel.textContent).toContain("6")
    expect(screen.getByText("charges left of 8")).toBeTruthy()
    expect(screen.getByText("412")).toBeTruthy()
    expect(screen.getByText("290")).toBeTruthy()
    expect(screen.getByText("auto, up to 300")).toBeTruthy()
    expect(screen.queryByText("Cars and people")).toBeNull()
    expect(screen.queryByRole("button", { name: /Repeatable run/ })).toBeNull()
    fireEvent.click(screen.getByRole("button", { name: /Detonate/ }))
    fireEvent.click(screen.getByRole("button", { name: /Reset/ }))
    fireEvent.click(screen.getByRole("button", { name: "Debris: auto" }))
    fireEvent.click(screen.getByRole("button", { name: /Switch game/ }))
    expect(detonate).toHaveBeenCalledTimes(1)
    expect(reset).toHaveBeenCalledTimes(1)
    expect(cycleDebris).toHaveBeenCalledTimes(1)
    expect(switchGame).toHaveBeenCalledTimes(1)
    expect(screen.getByText(/B sets them all off/)).toBeTruthy()
    expect(document.querySelectorAll('.mantine-Button-root:not([data-variant])').length).toBe(1)
  })
  it("shows each button's key", () => {
    act(() => stressStore.publish(demolition))
    render(<Hud />)
    expect(screen.getByText("B").tagName).toBe("KBD")
    expect(screen.getByText("Tab").tagName).toBe("KBD")
  })
  it("in the city, offers the repeatable run and shows how it is going", () => {
    const toggleRun = vi.fn()
    stressStore.controls = { setLevel: vi.fn(), setAuto: vi.fn(), toggleRun }
    act(() => stressStore.publish(base))
    const { unmount } = render(<Hud />)
    expect(screen.queryByLabelText("Demolition")).toBeNull()
    expect(screen.queryByRole("button", { name: /Detonate/ })).toBeNull()
    fireEvent.click(screen.getByRole("button", { name: "Repeatable run" }))
    expect(toggleRun).toHaveBeenCalled()
    expect(screen.getByText(/F get in or out of a car/)).toBeTruthy()
    expect(screen.getByText(/This is a load test, not a score/)).toBeTruthy()
    unmount()
    act(() => stressStore.publish({ ...base, running: true, runNote: "Run 40%, measuring." }))
    render(<Hud />)
    expect(screen.getByRole("button", { name: "Stop run" })).toBeTruthy()
    expect(screen.getByText("Run 40%, measuring.")).toBeTruthy()
  })
  it("covers the game while it loads, and shows why it can't start", () => {
    act(() => stressStore.publish({ ...base, loading: true }))
    const { unmount } = render(<Hud />)
    expect(screen.getByText("Building the city…")).toBeTruthy()
    unmount()
    act(() => stressStore.publish({ ...base, error: "This PC can't run WebGL, so the 3D test can't start." }))
    const onStop = vi.fn()
    render(<Hud onStop={onStop} />)
    expect(screen.getByRole("alert").textContent).toMatch(/can't run WebGL/)
    expect(screen.queryByText("Building the city…")).toBeNull()
    fireEvent.click(screen.getByRole("button", { name: "Stop test" }))
    expect(onStop).toHaveBeenCalled()
  })
  it("by default, Stop test asks the game to stop", () => {
    const stop = vi.fn()
    stressStore.controls = { setLevel: vi.fn(), setAuto: vi.fn(), stop }
    act(() => stressStore.publish(base))
    render(<Hud />)
    fireEvent.click(screen.getByRole("button", { name: "Stop test" }))
    expect(stop).toHaveBeenCalled()
  })
})
