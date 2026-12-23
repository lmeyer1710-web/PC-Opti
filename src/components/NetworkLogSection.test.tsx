import { afterEach, describe, expect, it, vi } from "vitest"
import { screen } from "@testing-library/react"
import { render } from "@/test/render"
import { api } from "@/lib/api"
import { NetworkLogSection } from "./NetworkLogSection"

afterEach(() => { delete (window as unknown as Record<string, unknown>).__TAURI_INTERNALS__; vi.restoreAllMocks() })

describe("NetworkLogSection", () => {
  it("shows invented figures under a sample label in the browser only", () => {
    render(<NetworkLogSection />)
    expect(screen.getByText("Sample data, not from this PC")).toBeTruthy()
  })
  it("shows nothing in the desktop app when the command is missing", async () => {
    (window as unknown as Record<string, unknown>).__TAURI_INTERNALS__ = {}
    vi.spyOn(api, "netLogStatus").mockRejectedValue(new Error("unknown command"))
    vi.spyOn(api, "netLogSummary").mockRejectedValue(new Error("unknown command"))
    const { container } = render(<NetworkLogSection />)
    await new Promise((r) => setTimeout(r, 20))
    expect(container.querySelector("[class*=Paper]")).toBeNull()
    expect(screen.queryByText("Network quality")).toBeNull()
  })
  it("shows real figures without a sample label in the desktop app", async () => {
    (window as unknown as Record<string, unknown>).__TAURI_INTERNALS__ = {}
    vi.spyOn(api, "netLogStatus").mockResolvedValue({ enabled: false, problem: null, outsideAddress: "1.1.1.1" })
    vi.spyOn(api, "netLogSummary").mockResolvedValue(null)
    render(<NetworkLogSection />)
    expect(await screen.findByText("Network quality")).toBeTruthy()
    expect(screen.queryByText("Sample data, not from this PC")).toBeNull()
  })
})
