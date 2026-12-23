import { screen } from "@testing-library/react"
import { beforeEach, describe, expect, it, vi } from "vitest"
import { render } from "@/test/render"
import * as wifi from "@/lib/wifi"
import { Radar } from "./Radar"

const base = wifi.mockSnapshot(60, 3)

const show = (over: Partial<wifi.RadarSnapshot>) => {
  vi.spyOn(wifi.radarApi, "sample").mockResolvedValue({ ...base, ...over })
}

beforeEach(() => vi.restoreAllMocks())

describe("WiFi radar", () => {
  it("says it is still when nothing moves, and always shows what it can't do", async () => {
    show({ movement: "still", movementLevel: 0.1 })
    render(<Radar />)
    expect(await screen.findByText("No movement sensed in the last 10 seconds.")).toBeTruthy()
    expect(screen.getByText("Still")).toBeTruthy()
    expect(screen.getByText(/It can't tell who, how many, or where/)).toBeTruthy()
  })

  it("says movement was sensed", async () => {
    show({ movement: "moving", movementLevel: 0.9 })
    render(<Radar />)
    expect(await screen.findByText(/Movement sensed near the PC/)).toBeTruthy()
    expect(screen.getByText("Moving")).toBeTruthy()
  })

  it("shows the seconds left while it learns, and never calls that still", async () => {
    show({ movement: "learning", learnLeft: 12 })
    render(<Radar />)
    expect(await screen.findByText(/12 seconds left/)).toBeTruthy()
    expect(screen.queryByText("Still")).toBeNull()
    expect(screen.getByText(/Stay still or leave the room/)).toBeTruthy()
  })

  it("explains why it can't read Wi-Fi instead of showing an empty room", async () => {
    show({ status: "needs-location", statusNote: "Turn on location access.", connected: null, nearby: [], movement: "unavailable" })
    render(<Radar />)
    expect(await screen.findByText("Turn on location access.")).toBeTruthy()
    expect(screen.getByText("No signal")).toBeTruthy()
    expect((screen.getByRole("button", { name: "Recalibrate" }) as HTMLButtonElement).disabled).toBe(true)
    // Nothing is measurable, so nothing pretends to be: no "0 networks", no live caption, no sensitivity to change.
    expect(screen.getByText("Nothing to show until Wi-Fi can be read.")).toBeTruthy()
    expect(screen.queryByText(/Yellow is your network/)).toBeNull()
    expect(document.querySelector(".mantine-Slider-root [data-disabled], .mantine-Slider-root[data-disabled], .mantine-Slider-thumb[data-disabled]")).not.toBeNull()
  })

  it("lists the connected network first, with numbered names only", async () => {
    show({ movement: "still" })
    render(<Radar />)
    expect(await screen.findByText("network-1")).toBeTruthy()
    expect(screen.getByText(/\(connected\)/)).toBeTruthy()
    expect(screen.getByText("network-2")).toBeTruthy()
  })

  it("recalibrates when asked", async () => {
    show({ movement: "still" })
    const cal = vi.spyOn(wifi.radarApi, "calibrate").mockResolvedValue()
    render(<Radar />)
    ;(await screen.findByRole("button", { name: "Recalibrate" })).click()
    expect(cal).toHaveBeenCalled()
  })
})

describe("when a look fails", () => {
  it("drops the old reading instead of calling the room still", async () => {
    const spy = vi.spyOn(wifi.radarApi, "sample").mockResolvedValueOnce({ ...base, movement: "still" }).mockRejectedValue(new Error("boom"))
    vi.useFakeTimers({ shouldAdvanceTime: true })
    render(<Radar />)
    expect(await screen.findByText("Still")).toBeTruthy()
    await vi.advanceTimersByTimeAsync(1100)
    expect(await screen.findByText("No signal")).toBeTruthy()
    expect(screen.queryByText("Still")).toBeNull()
    expect(screen.getByText(/Windows could not be asked about Wi-Fi/)).toBeTruthy()
    expect(spy).toHaveBeenCalledTimes(2)
    vi.useRealTimers()
  })
  it("says the sample room is not the real Wi-Fi", async () => {
    show({ movement: "still" })
    render(<Radar />)
    expect(await screen.findByText("Sample room, not your Wi-Fi")).toBeTruthy()
  })
})

describe("sample room", () => {
  it("learns first, then alternates quiet and a walk-by, and is never still while learning", () => {
    expect(wifi.mockSnapshot(5, 3).movement).toBe("learning")
    expect(wifi.mockSnapshot(5, 3).learnLeft).toBe(wifi.LEARN_SECONDS - 5)
    expect(wifi.mockSnapshot(40, 3).movement).toBe("still")
    expect(wifi.mockSnapshot(30 + 35, 3).movement).toBe("moving")
    expect(wifi.mockSnapshot(100, 3).movementHistory.length).toBe(60)
  })
  it("covers the two failure screens", () => {
    expect(wifi.mockSnapshot(1, 3, "nolocation").status).toBe("needs-location")
    expect(wifi.mockSnapshot(1, 3, "noradio").status).toBe("no-radio")
  })
})
