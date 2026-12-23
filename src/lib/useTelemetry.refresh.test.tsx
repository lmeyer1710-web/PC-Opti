import { act, render } from "@testing-library/react"
import { afterEach, describe, expect, it, vi } from "vitest"

afterEach(() => { vi.restoreAllMocks(); vi.resetModules() })

describe("changing the sensor refresh rate", () => {
  it("restarts the feed once per change, however many times it is changed", async () => {
    vi.resetModules()
    const live = new Set<unknown>()
    let started = 0
    const realSet = window.setInterval.bind(window), realClear = window.clearInterval.bind(window)
    vi.spyOn(window, "setInterval").mockImplementation(((fn: TimerHandler, ms?: number) => { const id = realSet(fn, ms); live.add(id); started++; return id }) as typeof window.setInterval)
    vi.spyOn(window, "clearInterval").mockImplementation(((id?: number) => { live.delete(id); realClear(id) }) as typeof window.clearInterval)
    const { useTelemetry } = await import("./useTelemetry")
    const Probe = () => { useTelemetry(); return null }
    const { unmount } = render(<Probe />)
    const base = live.size
    expect(base).toBeGreaterThan(0)
    // Each change starts the feed again exactly once. If the window listeners were added again on every restart,
    // the second change would restart it twice, the third four times, and so on.
    for (let i = 0; i < 4; i++) {
      started = 0
      act(() => { window.dispatchEvent(new Event("pcopti:refresh-changed")) })
      expect(started, `change ${i + 1} restarted the feed ${started} times`).toBe(1)
      expect(live.size).toBe(base)
    }
    unmount()
  })
})
