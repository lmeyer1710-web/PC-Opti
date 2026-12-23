import { fireEvent, screen, waitFor } from "@testing-library/react"
import { describe, expect, it, vi } from "vitest"
import { render } from "@/test/render"
import { WrongForm } from "./WrongForm"

describe("WrongForm", () => {
  it("opens, takes a reason, saves it and says where it is kept", async () => {
    const onReport = vi.fn(async () => {})
    render(<WrongForm title="Crash recording is off" onReport={onReport} />)
    fireEvent.click(screen.getByRole("button", { name: "This was wrong: Crash recording is off" }))
    fireEvent.change(screen.getByLabelText(/What was wrong/), { target: { value: "I turned it off on purpose" } })
    fireEvent.click(screen.getByRole("button", { name: "Confirm: this was wrong: Crash recording is off" }))
    await waitFor(() => expect(screen.getByRole("status").textContent).toContain("on this PC only"))
    expect(onReport).toHaveBeenCalledWith("I turned it off on purpose")
  })
  it("shows the refusal and keeps the form", async () => {
    render(<WrongForm title="T" onReport={async () => { throw new Error("Say what was wrong, in a few words.") }} />)
    fireEvent.click(screen.getByRole("button", { name: "This was wrong: T" }))
    fireEvent.click(screen.getByRole("button", { name: "Confirm: this was wrong: T" }))
    await waitFor(() => expect(screen.getByRole("alert").textContent).toContain("Say what was wrong"))
    expect(screen.getByLabelText(/What was wrong/)).toBeTruthy()
  })
  it("cancel closes it without reporting", () => {
    const onReport = vi.fn()
    render(<WrongForm title="T" onReport={onReport} />)
    fireEvent.click(screen.getByRole("button", { name: "This was wrong: T" }))
    fireEvent.click(screen.getByRole("button", { name: "Cancel" }))
    expect(screen.getByRole("button", { name: "This was wrong: T" })).toBeTruthy()
    expect(onReport).not.toHaveBeenCalled()
  })
})
