import { fireEvent, screen, waitFor } from "@testing-library/react"
import { describe, expect, it, vi } from "vitest"
import { render } from "@/test/render"
import { IgnoreForm } from "./IgnoreForm"

describe("IgnoreForm", () => {
  it("asks for a reason first and passes it with the optional date", async () => {
    const onIgnore = vi.fn().mockResolvedValue(undefined)
    render(<IgnoreForm title="Wi-Fi drops" onIgnore={onIgnore} />)
    fireEvent.click(screen.getByRole("button", { name: "Ignore: Wi-Fi drops" }))
    fireEvent.change(screen.getByLabelText(/Why are you ignoring it/), { target: { value: "Known, router is being replaced" } })
    fireEvent.change(screen.getByLabelText(/Look at it again on/), { target: { value: "2027-02-01" } })
    fireEvent.click(screen.getByRole("button", { name: "Confirm ignore: Wi-Fi drops" }))
    await waitFor(() => expect(onIgnore).toHaveBeenCalledWith("Known, router is being replaced", "2027-02-01"))
  })
  it("sends no date when none is chosen, and says what the app refused", async () => {
    const onIgnore = vi.fn().mockRejectedValue(new Error("Say why you are ignoring it, in a few words, so you can find out later."))
    render(<IgnoreForm title="Wi-Fi drops" onIgnore={onIgnore} />)
    fireEvent.click(screen.getByRole("button", { name: "Ignore: Wi-Fi drops" }))
    fireEvent.click(screen.getByRole("button", { name: "Confirm ignore: Wi-Fi drops" }))
    await waitFor(() => expect(screen.getByRole("alert").textContent).toContain("Say why you are ignoring it"))
    expect(onIgnore).toHaveBeenCalledWith("", null)
  })
  it("says the finding stays listed and is never fixed behind the person's back", () => {
    render(<IgnoreForm title="x" onIgnore={vi.fn()} />)
    fireEvent.click(screen.getByRole("button", { name: "Ignore: x" }))
    expect(screen.getByText(/stays listed under "Ignored by you"/)).toBeTruthy()
    expect(screen.getByText(/never fixes an ignored finding/)).toBeTruthy()
  })
})
