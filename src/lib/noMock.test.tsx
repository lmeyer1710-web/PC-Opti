import { afterEach, describe, expect, it, vi } from "vitest"
import { render, screen, waitFor } from "@testing-library/react"
import { MantineProvider } from "@mantine/core"
import { theme } from "@/theme"

// The desktop app must never show sample data. Sample data exists for the browser preview only.
// These tests run every argument-free api call both as the browser and as the desktop app (with a
// backend that has nothing to report) and fail if the desktop app comes back with what the browser shows.

const invoke = vi.fn(async () => [] as unknown)
vi.mock("@tauri-apps/api/core", () => ({ invoke: (...a: unknown[]) => (invoke as unknown as (...x: unknown[]) => Promise<unknown>)(...a) }))

const asDesktop = () => { (window as unknown as Record<string, unknown>).__TAURI_INTERNALS__ = {} }
const asBrowser = () => { delete (window as unknown as Record<string, unknown>).__TAURI_INTERNALS__ }
afterEach(() => { asBrowser(); invoke.mockClear(); vi.restoreAllMocks() })

// Calls that return a plain default rather than data: the user's own preferences start from defaults.
const DEFAULTS = new Set(["getSettings"])

const same = (a: unknown, b: unknown) => JSON.stringify(a) === JSON.stringify(b)

describe("the desktop app never returns browser sample data", () => {
  it("for any argument-free api call", async () => {
    const { api } = await import("./api")
    const calls = Object.entries(api).filter(([name, fn]) => typeof fn === "function" && fn.length === 0 && !/^(on|start|subscribe|close|fan(Setup|Remove|Apply|StopTest)|clear|reset|mark|resume|check|open)/.test(name) && !DEFAULTS.has(name))
    expect(calls.length).toBeGreaterThan(10)
    const leaks: string[] = []
    for (const [name, fn] of calls) {
      asBrowser()
      let sample: unknown
      try { sample = await (fn as () => Promise<unknown>)() } catch { continue }
      if (sample == null || (Array.isArray(sample) && sample.length === 0) || typeof sample === "boolean" || typeof sample === "string") continue
      asDesktop()
      let real: unknown
      try { real = await (fn as () => Promise<unknown>)() } catch { continue }
      const shared = Array.isArray(sample) && Array.isArray(real) ? real.some((r) => sample.some((s) => same(r, s))) : same(real, sample)
      if (shared) leaks.push(name)
    }
    expect(leaks).toEqual([])
  })

  it("for api reads that take arguments, and fails when a new one is added without being covered", async () => {
    const { api } = await import("./api")
    // Every read-like call with parameters must be listed here with arguments to try. A new getter that is
    // not listed fails this test, so nobody can add sample data behind an argument and slip past the guard.
    const WITH_ARGS: Record<string, unknown[]> = { getGameIcon: ["sample-game"], getDriveLatency: [24], getGameReadiness: ["sample-game"], getGameSaves: ["sample-game"], getGameTools: ["sample-game"], getUnloggedTweak: ["sample-tweak"], getConflictWarning: ["fans"] }
    const found = Object.entries(api).filter(([name, fn]) => typeof fn === "function" && fn.length > 0 && /^(get|list|view|read|load|find|history)/.test(name)).map(([name]) => name)
    expect(found.filter((n) => !(n in WITH_ARGS)), "add these to WITH_ARGS in noMock.test.tsx").toEqual([])
    const leaks: string[] = []
    for (const [name, args] of Object.entries(WITH_ARGS)) {
      const fn = (api as unknown as Record<string, (...a: unknown[]) => Promise<unknown>>)[name]
      expect(typeof fn, `${name} no longer exists: remove it from WITH_ARGS`).toBe("function")
      asBrowser()
      let sample: unknown
      try { sample = await fn(...args) } catch { continue }
      if (sample == null || (Array.isArray(sample) && sample.length === 0)) continue
      asDesktop()
      let real: unknown
      try { real = await fn(...args) } catch { continue }
      if (same(real, sample) || (Array.isArray(sample) && Array.isArray(real) && real.some((r) => sample.some((x) => same(r, x))))) leaks.push(name)
    }
    expect(leaks).toEqual([])
  })

  it("records no benchmark run, and refuses to invent one", async () => {
    const { api } = await import("./api")
    asDesktop()
    expect(await api.getBenchmarks()).toEqual([])
    expect(api.canRecordBenchmark()).toBe(false)
    await expect(api.recordBenchmark("Any game", "Run", 1)).rejects.toThrow(/not available/)
  })
})

describe("the desktop window", () => {
  it("has no sample-data badge and Benchmarks says what is missing", async () => {
    asDesktop()
    const { App } = await import("@/App")
    window.location.hash = "#/benchmarks"
    render(<MantineProvider theme={theme} forceColorScheme="dark"><App /></MantineProvider>)
    expect(await screen.findByText(/No benchmark runs yet/)).toBeTruthy()
    expect(screen.queryByText("Sample data")).toBeNull()
    expect(screen.queryByText(/Mock data/)).toBeNull()
    expect((screen.getByRole("button", { name: "Record a run" }) as HTMLButtonElement).disabled).toBe(true)
    await waitFor(() => expect(invoke).toHaveBeenCalled())
  })

  it("the browser preview does label its sample data", async () => {
    asBrowser()
    const { App } = await import("@/App")
    window.location.hash = "#/overview"
    render(<MantineProvider theme={theme} forceColorScheme="dark"><App /></MantineProvider>)
    expect(await screen.findByText("Sample data")).toBeTruthy()
  })
})
