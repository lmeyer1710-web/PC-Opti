import { act, renderHook } from "@testing-library/react"
import { afterEach, describe, expect, it, vi } from "vitest"
import { setMotionSetting } from "@/lib/motion"
import { useCountUp } from "./useCountUp"

afterEach(() => { setMotionSetting(false); vi.restoreAllMocks() })

describe("useCountUp", () => {
  it("returns the target at once when animations are off", () => {
    const { result } = renderHook(() => useCountUp(52))
    expect(result.current).toBe(52)
  })
  it("passes a missing number through", () => {
    const { result } = renderHook(() => useCountUp(null))
    expect(result.current).toBeNull()
  })
  it("counts up to the target and stops there when animations are on", async () => {
    setMotionSetting(true)
    let now = 0
    vi.spyOn(performance, "now").mockImplementation(() => now)
    const frames: FrameRequestCallback[] = []
    vi.spyOn(window, "requestAnimationFrame").mockImplementation((cb) => { frames.push(cb); return frames.length })
    const { result } = renderHook(() => useCountUp(100, 700))
    expect(result.current).toBe(0)
    now = 350; await act(async () => frames.shift()?.(now))
    expect(result.current).toBeGreaterThan(50)
    expect(result.current).toBeLessThan(100)
    now = 700; await act(async () => frames.shift()?.(now))
    expect(result.current).toBe(100)
  })
  it("keeps the final number in the accessible name while counting", async () => {
    setMotionSetting(true)
    vi.spyOn(performance, "now").mockImplementation(() => 0)
    vi.spyOn(window, "requestAnimationFrame").mockImplementation(() => 1)
    const { Metric } = await import("@/components/Metric")
    const { render: r, screen: sc } = await import("@/test/render").then(async (m) => ({ render: m.render, screen: (await import("@testing-library/react")).screen }))
    r(<Metric value={52} label="Score" unit="/100" countUp />)
    expect(sc.getByLabelText("52/100")).toBeTruthy()
  })
})
