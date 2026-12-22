import { act, renderHook } from "@testing-library/react"
import { afterEach, describe, expect, it, vi } from "vitest"
import { useTelemetry } from "./useTelemetry"

describe("useTelemetry", () => {
  afterEach(() => vi.restoreAllMocks())
  it("keeps 60 samples and does not redraw while the window is hidden", async () => {
    vi.useFakeTimers()
    let renders = 0
    const { result } = renderHook(() => { renders++; return useTelemetry() })
    expect(result.current.length).toBe(60)
    const hidden = vi.spyOn(document, "hidden", "get").mockReturnValue(true)
    const before = renders
    await act(async () => { await vi.advanceTimersByTimeAsync(3000) })
    expect(renders).toBe(before)
    hidden.mockReturnValue(false)
    await act(async () => { document.dispatchEvent(new Event("visibilitychange")) })
    expect(renders).toBeGreaterThan(before)
    expect(result.current.length).toBe(60)
    vi.useRealTimers()
  })
})
