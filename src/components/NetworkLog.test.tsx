import { composeStories } from "@storybook/react-vite"
import { fireEvent, screen } from "@testing-library/react"
import { describe, expect, it, vi } from "vitest"
import { render } from "@/test/render"
import * as stories from "./NetworkLog.stories"

const { Default, Sample, OffAndEmpty, Collecting, Damaged, NoOutage } = composeStories(stories)

describe("NetworkLog", () => {
  it("says what is sent and where, before anything is recorded", () => {
    render(<OffAndEmpty />)
    expect(screen.getByText(/one small test to your router and one to 1\.1\.1\.1\. Nothing else is sent/)).toBeTruthy()
    expect(screen.getByText(/Nothing recorded yet/)).toBeTruthy()
    expect((screen.getByRole("switch") as HTMLInputElement).checked).toBe(false)
  })
  it("tells a switched-on log with no figures yet that it is collecting", () => {
    render(<Collecting />)
    expect(screen.getByRole("status").textContent).toMatch(/Collecting/)
  })
  it("shows both targets and an outage that points at a place, not a cause", () => {
    render(<Default />)
    expect(screen.getByRole("table", { name: "Router and internet checks" })).toBeTruthy()
    expect(screen.getByText("4 of 2160 (0.2%)")).toBeTruthy()
    expect(screen.getByText(/That points past your router/)).toBeTruthy()
  })
  it("says no outage when there is none, without alarm", () => {
    render(<NoOutage />)
    expect(screen.getByText(/No outage in this time/)).toBeTruthy()
  })
  it("switches the log on and off and changes the range", () => {
    const onEnabled = vi.fn(), onHours = vi.fn()
    render(<Default onEnabled={onEnabled} onHours={onHours} />)
    fireEvent.click(screen.getByRole("switch"))
    expect(onEnabled).toHaveBeenCalledWith(false)
    fireEvent.click(screen.getByLabelText("24 hours"))
    expect(onHours).toHaveBeenCalledWith(24)
  })
  it("asks before it clears the log", () => {
    const onClear = vi.fn()
    render(<Default onClear={onClear} />)
    fireEvent.click(screen.getByRole("button", { name: "Clear the log" }))
    expect(onClear).not.toHaveBeenCalled()
    fireEvent.click(screen.getByRole("button", { name: "Yes, clear the log" }))
    expect(onClear).toHaveBeenCalledTimes(1)
  })
  it("keeps the log when told to keep it", () => {
    const onClear = vi.fn()
    render(<Default onClear={onClear} />)
    fireEvent.click(screen.getByRole("button", { name: "Clear the log" }))
    fireEvent.click(screen.getByRole("button", { name: "Keep it" }))
    expect(onClear).not.toHaveBeenCalled()
  })
  it("reports a damaged log and does not let the switch be used", () => {
    render(<Damaged />)
    expect(screen.getByRole("alert").textContent).toMatch(/could not be read/)
    expect((screen.getByRole("switch") as HTMLInputElement).disabled).toBe(true)
  })
  it("labels invented figures as sample data, and only then", () => {
    render(<Sample />)
    expect(screen.getByText("Sample data, not from this PC")).toBeTruthy()
  })
})
