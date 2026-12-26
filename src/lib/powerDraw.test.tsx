import { beforeEach, describe, expect, it } from "vitest"
import { costPerHour, gpuPower, money, parsePrice, savePrice, savedPrice, watts } from "./powerDraw"

beforeEach(() => window.localStorage.clear())

describe("gpuPower", () => {
  it("averages only the samples that had a reading, and says how many", () => {
    const p = gpuPower([{ gpuPowerW: 100 }, { gpuPowerW: null }, {}, { gpuPowerW: 200 }])
    expect(p).toEqual({ now: 200, average: 150, readings: 2 })
  })
  it("gives nothing, never 0 W, when the card reports no power", () => {
    expect(gpuPower([{ gpuPowerW: null }, {}])).toEqual({ now: null, average: null, readings: 0 })
    expect(gpuPower([])).toEqual({ now: null, average: null, readings: 0 })
  })
  it("does not believe a negative, an absurd or a non-number reading", () => {
    expect(gpuPower([{ gpuPowerW: -5 }, { gpuPowerW: 99999 }, { gpuPowerW: Number.NaN }, { gpuPowerW: Infinity }]).readings).toBe(0)
  })
  it("shows no current value when only the newest sample has none", () => {
    const p = gpuPower([{ gpuPowerW: 120 }, { gpuPowerW: null }])
    expect(p.now).toBeNull()
    expect(p.average).toBe(120)
  })
})

describe("price", () => {
  it.each([["0.30", 0.3], ["0,30", 0.3], [" 1 ", 1], ["0.1234", 0.1234], ["10", 10]])("%j reads as %d", (t, n) => expect(parsePrice(t)).toBe(n))
  it.each([[""], ["abc"], ["-1"], ["1e3"], ["11"], ["0.12345"], ["1.2.3"], ["NaN"], ["$0.30"]])("%j is refused", (t) => expect(parsePrice(t)).toBeNull())
  it("costs 200 W for an hour at 0.30 per kWh as 0.06", () => {
    expect(money(costPerHour(200, 0.3))).toBe("0.06")
    expect(money(costPerHour(1, 0.1))).toBe("under 0.01")
  })
  it("keeps a good price, drops a bad one, and survives damaged storage", () => {
    savePrice("0.25"); expect(savedPrice()).toBe("0.25")
    savePrice("lots"); expect(savedPrice()).toBe("")
    window.localStorage.setItem("pcopti.kwhPrice", "{")
    expect(savedPrice()).toBe("")
  })
  it("writes watts to one decimal below 10 and whole above", () => {
    expect([watts(7.46), watts(150.4)]).toEqual(["7.5 W", "150 W"])
  })
})
