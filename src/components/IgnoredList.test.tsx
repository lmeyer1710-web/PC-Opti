import { fireEvent, screen } from "@testing-library/react"
import { describe, expect, it, vi } from "vitest"
import { render } from "@/test/render"
import { IgnoredList } from "./IgnoredList"

const one = { id: "wifi.driver-drops", title: "Wi-Fi drops after a driver change", reason: "Router is being replaced", ignoredOn: "2026-12-22", revisitOn: "2027-02-01" }

describe("IgnoredList", () => {
  it("lists what was ignored with the reason and the day to look again, and can stop ignoring", () => {
    const onUnignore = vi.fn()
    render(<IgnoredList ignored={[one]} onUnignore={onUnignore} />)
    expect(screen.getByText("Ignored by you")).toBeTruthy()
    expect(screen.getByText(/Router is being replaced\. Ignored on 2026-12-22; Lathe asks again on 2027-02-01/)).toBeTruthy()
    fireEvent.click(screen.getByRole("button", { name: "Stop ignoring: Wi-Fi drops after a driver change" }))
    expect(onUnignore).toHaveBeenCalledWith("wifi.driver-drops")
  })
  it("says when an ignored finding is back", () => {
    render(<IgnoredList ignored={[]} reappeared={[{ id: "x", ignoredOn: "2026-12-01", why: "Wi-Fi drops are back and worse than when you ignored them." }]} onUnignore={vi.fn()} />)
    expect(screen.getByText("An ignored finding is back")).toBeTruthy()
    expect(screen.getByText(/back and worse/)).toBeTruthy()
  })
  it("shows nothing when there is nothing", () => {
    const { container } = render(<IgnoredList ignored={[]} onUnignore={vi.fn()} />)
    expect(container.querySelector("table, [role=alert]")).toBeNull()
  })
})
