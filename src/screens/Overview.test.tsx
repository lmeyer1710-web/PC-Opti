import { fireEvent, screen, waitFor } from "@testing-library/react"
import { describe, expect, it, vi } from "vitest"
import { api } from "@/lib/api"
import { render } from "@/test/render"
import { Overview } from "./Overview"

describe("Home", () => {
  it("answers is my PC ok, what needs me, with one primary button", async () => {
    const { container } = render(<Overview />)
    expect(await screen.findByText(/worth a look\.|Nothing needs fixing right now\./)).toBeTruthy()
    expect(await screen.findByText("Needs a look")).toBeTruthy()
    expect(screen.getAllByRole("button", { name: /^View:/ }).length).toBeLessThanOrEqual(4)
    // The one filled button is the best next action; quick actions are plain buttons.
    const primary = [...container.querySelectorAll(".mantine-Button-root:not([data-variant])")]
    expect(primary).toHaveLength(1)
    expect(primary[0].textContent).toMatch(/Fix in Health check|Open Optimizations|Run health check/)
  })
  it("reads top to bottom as status, alerts, needs a look, your games, right now, recent changes", async () => {
    render(<Overview />)
    await screen.findByText("Needs a look")
    await screen.findByText("Right now")
    const heads = screen.getAllByRole("heading", { level: 2 }).map((h) => h.textContent)
    const order = ["Alerts", "Needs a look", "Your games", "Right now", "Recent changes"].filter((t) => heads.includes(t))
    expect(heads.filter((t) => order.includes(t ?? ""))).toEqual(order)
    expect(heads).toContain("Needs a look")
    expect(heads).toContain("Right now")
  })
  it("keeps the two quick actions in the header, as plain buttons, with no Quick actions section", async () => {
    render(<Overview />)
    await screen.findByText("Needs a look")
    expect(screen.queryByText("Quick actions")).toBeNull()
    for (const name of ["Run health check", "Create restore point"]) {
      const b = screen.getAllByRole("button", { name }).find((x) => x.getAttribute("data-variant") === "default")
      expect(b).toBeTruthy()
    }
  })
  it("does not call the PC fine when the health check could not be read", async () => {
    vi.spyOn(api, "getHealth").mockRejectedValue(new Error("no"))
    const { container } = render(<Overview />)
    expect(await screen.findByText("The health check couldn't be read.")).toBeTruthy()
    expect(await screen.findByText("Nothing has been checked yet.")).toBeTruthy()
    expect(screen.queryByText("Nothing needs you.")).toBeNull()
    expect(screen.queryByText("Nothing needs fixing right now.")).toBeNull()
    const primary = [...container.querySelectorAll(".mantine-Button-root:not([data-variant])")]
    expect(primary.map((b) => b.textContent)).toEqual(["Run health check"])
    vi.restoreAllMocks()
  })
  it("keeps the graph behind Show graph while the numbers stay visible", async () => {
    render(<Overview />)
    expect(await screen.findByText("CPU temperature")).toBeTruthy()
    expect(screen.queryByText("Hide graph")).toBeNull()
    fireEvent.click(screen.getByRole("button", { name: "Show graph" }))
    expect(screen.getByRole("button", { name: "Hide graph" })).toBeTruthy()
  })
  it("offers the quick actions and the games", async () => {
    render(<Overview />)
    expect(await screen.findByRole("button", { name: "Create restore point" })).toBeTruthy()
    expect(screen.getByRole("button", { name: "Run health check" })).toBeTruthy()
    expect(await screen.findByText("Your games")).toBeTruthy()
  })

  it("lists the last changes with a link to all of them", async () => {
    // The sample changes are from December 2026, shown without a year only while that is the current year.
    vi.useFakeTimers({ toFake: ["Date"] })
    vi.setSystemTime(new Date("2026-12-31T12:00:00Z"))
    render(<Overview />)
    expect(await screen.findByText("Recent changes")).toBeTruthy()
    expect(screen.getAllByText("18 Dec, 02:10").length).toBe(3)
    expect(screen.getByText("All changes and restore points")).toBeTruthy()
    vi.useRealTimers()
  })
  it("shows alerts, labelled as samples in the browser, and dismisses one", async () => {
    render(<Overview />)
    expect(await screen.findByText("Crash recording is turned off")).toBeTruthy()
    expect(screen.getByText("Sample data, not from this PC")).toBeTruthy()
    fireEvent.click(screen.getByRole("button", { name: "Dismiss: Crash recording is turned off" }))
    await waitFor(() => expect(screen.queryByText("Crash recording is turned off")).toBeNull())
    expect(screen.getByText("Wi-Fi dropped 14 times this week")).toBeTruthy()
  })
  it("tells you when Windows put back a setting Lathe changed, and offers no silent fix", async () => {
    vi.spyOn(api, "getResetTweaks").mockResolvedValue([{ tweakId: "hags", setAt: "2026-12-19T02:10:00Z", now: "Off", wanted: "On", afterWindowsChange: "Windows update KB1" }])
    render(<Overview />)
    expect(await screen.findByText("A setting Lathe changed was put back")).toBeTruthy()
    expect(screen.getByRole("button", { name: "Review and reapply" })).toBeTruthy()
    vi.restoreAllMocks()
  })
  it("shows no banner when every setting still holds", async () => {
    vi.spyOn(api, "getResetTweaks").mockResolvedValue([])
    render(<Overview />)
    await screen.findByText("Needs a look")
    expect(screen.queryByText(/put back/)).toBeNull()
    vi.restoreAllMocks()
  })
})
