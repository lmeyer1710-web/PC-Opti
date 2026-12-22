import { describe, expect, it } from "vitest"
import { day, when } from "./format"

describe("date format", () => {
  it("writes a day and a time the same way everywhere", () => {
    expect(when("2026-12-18 02:10:51")).toBe("18 Dec, 02:10")
    expect(day("2026-12-17 22:10")).toBe("17 Dec")
  })
  it("leaves text that is not a timestamp alone", () => {
    expect(when("never")).toBe("never")
  })
})
