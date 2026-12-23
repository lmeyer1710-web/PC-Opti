import { fireEvent, screen, waitFor } from "@testing-library/react"
import { describe, expect, it } from "vitest"
import { render } from "@/test/render"
import { msText } from "@/lib/driveLatency"
import { DriveLatency } from "./DriveLatency"

describe("DriveLatency", () => {
  it("shows what it records and only then the figures, and labels samples", async () => {
    render(<DriveLatency />)
    expect(await screen.findByText(/numbers and times only/)).toBeTruthy()
    expect(await screen.findByText("Reads")).toBeTruthy()
    expect(screen.getByText("Sample data, not from this PC")).toBeTruthy()
    expect(document.body.textContent).toContain("0.4 ms")
  })
  it("never shows zero for an idle drive, and gives no verdict words", async () => {
    expect(msText(null)).toBe("No activity")
    const { container } = render(<DriveLatency />)
    await screen.findByText("Reads")
    const t = [...container.querySelectorAll("p, td, th, label, span")].map((n) => n.textContent).join(" ")
    expect(t).not.toMatch(/\b(good|bad|slow drive|healthy|failing)\b/i)
    expect(t).toContain("No activity")
  })
  it("hides the figures when recording is switched off", async () => {
    render(<DriveLatency />)
    await screen.findByText("Reads")
    fireEvent.click(screen.getByRole("switch"))
    await waitFor(() => expect(screen.queryByText("Reads")).toBeNull())
    fireEvent.click(screen.getByRole("switch"))
    await screen.findByText("Reads")
  })
  it("asks before clearing the history", async () => {
    render(<DriveLatency />)
    fireEvent.click(await screen.findByRole("button", { name: "Clear history" }))
    expect(await screen.findByText(/deletes the numbers Lathe has recorded/)).toBeTruthy()
  })
})
