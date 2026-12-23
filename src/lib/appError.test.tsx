import { describe, expect, it } from "vitest"
import { toAppError } from "@/lib/appError"

describe("toAppError", () => {
  it("keeps a valid { code, message } as it is", () => {
    expect(toAppError({ code: "denied", message: "Windows did not allow this." })).toEqual({ code: "denied", message: "Windows did not allow this." })
    expect(toAppError({ code: "needs_admin", message: "Run as administrator." }).code).toBe("needs_admin")
  })

  it("turns an old plain-string rejection into code failed", () => {
    expect(toAppError("Run a scan first.")).toEqual({ code: "failed", message: "Run a scan first." })
  })

  it("accepts an Error", () => {
    expect(toAppError(new Error("boom"))).toEqual({ code: "failed", message: "boom" })
  })

  it("never returns an unknown code, an empty message or a non-string", () => {
    expect(toAppError({ code: "teapot", message: "x" }).code).toBe("failed")
    expect(toAppError({ code: 7, message: 9 })).toEqual({ code: "failed", message: "Something went wrong." })
    for (const v of [undefined, null, 42, true, [], {}, "", "   ", new Error("")]) {
      const a = toAppError(v)
      expect(typeof a.code).toBe("string")
      expect(a.message.length).toBeGreaterThan(0)
    }
  })

  it("cleans control characters and cuts very long text", () => {
    const a = toAppError("a\u0000b\nc\u001b[31mred")
    expect(a.message).not.toMatch(/[\u0000-\u001f]/)
    expect(toAppError("x".repeat(5000)).message.length).toBe(300)
    expect(toAppError("héllo — ✓ 日本語").message).toBe("héllo — ✓ 日本語")
  })
})
