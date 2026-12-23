import { beforeEach, describe, expect, it, vi } from "vitest"

// Lathe's display choices live in this window's storage, which a person (or a crash) can leave damaged.
// Whatever is in there, the app starts with a sensible value and a reset puts back the defaults.

beforeEach(() => { window.localStorage.clear(); vi.resetModules() })

describe("display choices read from damaged storage", () => {
  it.each([["", "C"], ["f", "C"], ["Kelvin", "C"], ["{", "C"], ["null", "C"], ["F", "F"]])("temperature unit %j reads as %s", async (stored, want) => {
    window.localStorage.setItem("pcopti.tempUnit", stored)
    const { getTempUnit } = await import("./units")
    expect(getTempUnit()).toBe(want)
  })
  it.each([["", 1000], ["abc", 1000], ["NaN", 1000], ["Infinity", 1000], ["-5", 1000], ["100", 1000], ["99999", 1000], ["{}", 1000], ["250", 250], ["5000", 5000], ["1500.4", 1500]])("sensor refresh %j reads as %d", async (stored, want) => {
    window.localStorage.setItem("pcopti.refreshMs", stored)
    const { savedRefreshMs } = await import("./units")
    expect(savedRefreshMs()).toBe(want)
  })
  it("a storage that throws gives the defaults", async () => {
    vi.spyOn(Storage.prototype, "getItem").mockImplementation(() => { throw new Error("blocked") })
    const { getTempUnit, savedRefreshMs } = await import("./units")
    expect([getTempUnit(), savedRefreshMs()]).toEqual(["C", 1000])
    vi.restoreAllMocks()
  })
})

describe("resetDisplayDefaults", () => {
  it("puts back Celsius and one second, and keeps nothing else", async () => {
    window.localStorage.setItem("pcopti.other", "keep")
    const { setTempUnit, saveRefreshMs, getTempUnit, savedRefreshMs, resetDisplayDefaults } = await import("./units")
    setTempUnit("F"); saveRefreshMs(2500)
    resetDisplayDefaults()
    expect([getTempUnit(), savedRefreshMs()]).toEqual(["C", 1000])
    expect(window.localStorage.getItem("pcopti.other")).toBe("keep")
  })
})
