import { useState } from "react"
import { fireEvent, screen } from "@testing-library/react"
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest"
import { render } from "@/test/render"
import { ErrorBoundary, reasonOf } from "./ErrorBoundary"

function Throws({ message }: { message: string }): never {
  throw new Error(message)
}

function Fine() {
  return <p>the rest works</p>
}

beforeEach(() => {
  vi.spyOn(console, "error").mockImplementation(() => {})
})
afterEach(() => vi.restoreAllMocks())

describe("ErrorBoundary", () => {
  it("shows what failed and why, and the cards beside it keep working", () => {
    render(
      <div>
        <ErrorBoundary what="Drive card"><Throws message="bad data" /></ErrorBoundary>
        <ErrorBoundary what="Memory card"><Fine /></ErrorBoundary>
      </div>,
    )
    expect(screen.getByRole("alert").textContent).toContain("Drive card: this part failed")
    expect(screen.getByText("bad data")).toBeTruthy()
    expect(screen.getByText("the rest works")).toBeTruthy()
    expect(screen.getByText(/Nothing on your PC was changed/)).toBeTruthy()
  })

  it("draws the part again on Try again, and recovers when the cause is gone", () => {
    function Flaky() {
      const [broken, setBroken] = useState(true)
      return (
        <div>
          <button onClick={() => setBroken(false)}>fix</button>
          <ErrorBoundary what="Card">{broken ? <Throws message="boom" /> : <Fine />}</ErrorBoundary>
        </div>
      )
    }
    render(<Flaky />)
    expect(screen.getByRole("alert")).toBeTruthy()
    fireEvent.click(screen.getByText("fix"))
    fireEvent.click(screen.getByText("Try again"))
    expect(screen.queryByRole("alert")).toBeNull()
    expect(screen.getByText("the rest works")).toBeTruthy()
  })

  it("keeps paths and stack text out of the reason and keeps it short", () => {
    expect(reasonOf(new Error(String.raw`could not read C:\Users\Me\AppData\Roaming\x.json now`))).toBe("could not read a file now")
    expect(reasonOf(new Error("failed at /home/me/app/src/x.ts"))).toBe("failed at a file")
    expect(reasonOf(new Error("x".repeat(400))).length).toBeLessThanOrEqual(160)
    expect(reasonOf(new Error(""))).toBe("No reason was given.")
    expect(reasonOf(undefined)).toBe("No reason was given.")
  })
})
