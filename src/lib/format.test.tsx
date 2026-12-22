import { describe, expect, it } from "vitest"
import { day, when } from "./format"

describe("date format", () => {
  const now = new Date("2026-12-22T12:00:00")
  it("writes a day and a time the same way everywhere", () => {
    expect(when("2026-12-18 02:10:51", now)).toBe("18 Dec, 02:10")
    expect(day("2026-12-17 22:10", now)).toBe("17 Dec")
  })
  it("adds the year when it is not this year", () => {
    expect(when("2025-12-18 02:10:51", now)).toBe("18 Dec 2025, 02:10")
    expect(day("2025-03-01", now)).toBe("1 Mar 2025")
  })
  it("leaves text that is not a timestamp alone", () => {
    expect(when("never")).toBe("never")
  })
})
