import { fireEvent, screen } from "@testing-library/react"
import { describe, expect, it, vi } from "vitest"
import { render } from "@/test/render"
import { api, type LogEntry } from "@/lib/api"
import { RestoreLog } from "./RestoreLog"

const entries = (n: number): LogEntry[] =>
  Array.from({ length: n }, (_, i) => ({ id: `e${i}`, time: new Date(1_700_000_000_000 + i).toISOString(), area: "registry", target: `HKCU\\Software\\Test\\Value${i}`, from: "0", to: "1", reverted: false }) as LogEntry)

describe("Restore & log with a long history", () => {
  it("shows the newest 100 changes and lets the rest be loaded on request", async () => {
    vi.spyOn(api, "getLog").mockResolvedValue(entries(250))
    render(<RestoreLog />)
    expect(await screen.findByText(/Value0$/)).toBeTruthy()
    expect(screen.queryByText(/Value100$/)).toBeNull()
    fireEvent.click(screen.getByRole("button", { name: /Show 100 more/ }))
    expect(await screen.findByText(/Value100$/)).toBeTruthy()
    expect(screen.queryByText(/Value200$/)).toBeNull()
    fireEvent.click(screen.getByRole("button", { name: /Show 50 more/ }))
    expect(await screen.findByText(/Value249$/)).toBeTruthy()
    expect(screen.queryByRole("button", { name: /Show .* more/ })).toBeNull()
  })

  it("draws only the first page of a very long history", async () => {
    vi.spyOn(api, "getLog").mockResolvedValue(entries(2000))
    render(<RestoreLog />)
    await screen.findByText(/Value0$/)
    expect(document.querySelectorAll("tbody tr").length).toBe(100)
  })
})
