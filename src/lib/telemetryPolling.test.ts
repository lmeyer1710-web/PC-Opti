import { afterEach, describe, expect, it, vi } from "vitest"

const invoke = vi.fn(async () => null)
vi.mock("@tauri-apps/api/core", () => ({ invoke }))

describe("sensor polling in the desktop app", () => {
  afterEach(() => { delete (window as unknown as Record<string, unknown>).__TAURI_INTERNALS__; vi.useRealTimers(); vi.restoreAllMocks(); invoke.mockClear() })

  it("asks the app for a sample while visible and stops asking while the window is hidden", async () => {
    ;(window as unknown as Record<string, unknown>).__TAURI_INTERNALS__ = {}
    vi.useFakeTimers()
    const { subscribeTelemetry } = await import("./api")
    const stop = subscribeTelemetry(() => {}, 1000)
    await vi.advanceTimersByTimeAsync(3000)
    const asked = invoke.mock.calls.length
    expect(asked).toBeGreaterThanOrEqual(2)
    vi.spyOn(document, "hidden", "get").mockReturnValue(true)
    await vi.advanceTimersByTimeAsync(5000)
    expect(invoke.mock.calls.length).toBe(asked)
    stop()
  })
})
