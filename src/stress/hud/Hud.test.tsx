import { act, fireEvent, screen } from "@testing-library/react"
import { describe, expect, it, vi } from "vitest"
import { render } from "@/test/render"
import { stressStore } from "../state"
import { Hud } from "./Hud"
import { bandOf, BANDS } from "./levels"

const base = { level: 5, auto: true, frameMs: 16.7, mode: "walk" as const, cars: 40, pedestrians: 60, cpuTemp: null, gpuTemp: null }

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
})
