import { fireEvent, screen } from "@testing-library/react"
import { describe, expect, it } from "vitest"
import { render } from "@/test/render"
import { RestoreLog } from "./RestoreLog"

describe("Restore & log", () => {
  it("names a change after its tweak and keeps the raw path for anything else", async () => {
    render(<RestoreLog />)
    expect(await screen.findByText("Hardware-accelerated GPU scheduling")).toBeTruthy()
    expect(screen.getByText(/Mouse.MouseSpeed/)).toBeTruthy()
  })
  it("opens the normal change dialog from Reapply instead of changing anything", async () => {
    render(<RestoreLog />)
    fireEvent.click(await screen.findByRole("tab", { name: "Timeline" }))
    expect((await screen.findAllByText("Sample data, not from this PC")).length).toBeGreaterThan(0)
    fireEvent.click(await screen.findByRole("button", { name: "Reapply" }))
    expect(await screen.findByText("Reapply Hardware-accelerated GPU scheduling")).toBeTruthy()
    expect(screen.getByLabelText("Create restore point first")).toBeTruthy()
  })
})

describe("Restore & log history tab", () => {
  it("lists what Lathe changed by action, labelled as a sample in the browser", async () => {
    render(<RestoreLog />)
    fireEvent.click(await screen.findByRole("tab", { name: "History" }))
    expect(await screen.findByText("What Lathe changed")).toBeTruthy()
    expect((await screen.findAllByText("Sample data, not from this PC")).length).toBeGreaterThan(0)
    expect(screen.getAllByText(/throttling/i).length).toBeGreaterThan(0)
  })
})
