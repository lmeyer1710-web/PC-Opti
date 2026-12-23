import { describe, expect, it } from "vitest"
import { screen } from "@testing-library/react"
import { render } from "@/test/render"
import { StateNote } from "@/components/StateNote"
import { availabilityText } from "@/lib/availability"

describe("StateNote", () => {
  it("announces loading politely and an error as it appears", () => {
    render(<><StateNote kind="loading" /><StateNote kind="error">Not available: could not read.</StateNote></>)
    expect(screen.getByRole("status").textContent).toBe("Reading...")
    expect(screen.getByRole("alert").textContent).toContain("could not read")
  })
  it("words the four availability states the same way the backend does, and never as a verdict", () => {
    expect(availabilityText({ state: "available" })).toBe("Available on this PC.")
    expect(availabilityText({ state: "notMeasured", because: "the driver did not report it" })).toBe("Not measured: the driver did not report it")
    expect(availabilityText({ state: "notAvailable", because: "this Windows is too old" })).toBe("Not available on this PC, because this Windows is too old.")
    expect(availabilityText({ state: "needsAdmin" })).toContain("administrator")
    render(<StateNote kind="availability" value={{ state: "notAvailable", because: "x" }} />)
    expect(document.body.textContent).not.toMatch(/\b(error|failed|bad|good)\b/i)
  })
})
