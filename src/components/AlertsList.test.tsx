import { fireEvent, screen, within } from "@testing-library/react"
import { describe, expect, it, vi } from "vitest"
import { render } from "@/test/render"
import { AlertsList } from "@/components/AlertsList"
import type { AlertsView } from "@/lib/alerts"

const a = (key: string, severity = "warn") => ({ key, source: "scan", title: `Title ${key}`, text: `Text ${key}`, severity, firstSeen: 1_766_455_800 })
const view: AlertsView = { alerts: [a("one", "problem"), a("two")], history: [{ alert: a("old"), how: "dismissed", at: 1_766_455_900 }, { alert: a("gone"), how: "cleared", at: 1_766_455_950 }], count: 2 }
const noop = { onDismiss: vi.fn(), onSnooze: vi.fn() }

describe("AlertsList", () => {
  it("lists each alert with its level, wording and the date it was first seen", () => {
    render(<AlertsList view={view} {...noop} />)
    expect(screen.getByText("Title one")).toBeTruthy()
    expect(screen.getByText("Text two")).toBeTruthy()
    expect(screen.getByLabelText("Problem")).toBeTruthy()
    expect(screen.getByLabelText("Worth fixing")).toBeTruthy()
    expect(screen.getAllByText(/First seen 23 Dec/).length).toBe(2)
  })
  it("dismisses one alert by its key", () => {
    const onDismiss = vi.fn()
    render(<AlertsList view={view} onDismiss={onDismiss} onSnooze={vi.fn()} />)
    fireEvent.click(screen.getByRole("button", { name: "Dismiss: Title two" }))
    expect(onDismiss).toHaveBeenCalledWith("two")
  })
  it("snoozes for one hour, one day or one week, nothing else", async () => {
    const onSnooze = vi.fn()
    render(<AlertsList view={view} onDismiss={vi.fn()} onSnooze={onSnooze} />)
    fireEvent.click(screen.getByRole("button", { name: "Snooze: Title one" }))
    const items = await screen.findAllByRole("menuitem")
    expect(items.map((i) => i.textContent)).toEqual(["For 1 hour", "For 1 day", "For 1 week"])
    fireEvent.click(items[1])
    expect(onSnooze).toHaveBeenCalledWith("one", 24)
  })
  it("says why the list is empty, and that alerts never pop up in a game", () => {
    render(<AlertsList view={{ alerts: [], history: [], count: 0 }} {...noop} />)
    expect(screen.getByText(/No alerts/)).toBeTruthy()
    expect(screen.getByText(/does not pop one up while a game is running/)).toBeTruthy()
  })
  it("keeps history behind a link, with how each one ended", () => {
    render(<AlertsList view={view} {...noop} />)
    expect(screen.queryByText("Title old")).toBeNull()
    fireEvent.click(screen.getByRole("button", { name: "History (2)" }))
    const row = screen.getByText("Title old").closest("tr")!
    expect(within(row).getByText(/Dismissed/)).toBeTruthy()
    expect(screen.getByText(/Gone in a later scan/)).toBeTruthy()
  })
  it("labels sample data in the browser", () => {
    render(<AlertsList view={view} {...noop} sample />)
    expect(screen.getByText("Sample data, not from this PC")).toBeTruthy()
  })
})
