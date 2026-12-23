import { afterEach, describe, expect, it, vi } from "vitest"
import { fireEvent, screen, waitFor } from "@testing-library/react"
import { render } from "@/test/render"
import { PcFacts } from "@/components/PcFacts"
import { api } from "@/lib/api"
import { sampleRestoreCheck } from "@/lib/pcFacts"

afterEach(() => vi.restoreAllMocks())

describe("PcFacts", () => {
  it("shows the four facts in plain words, labelled as sample data in the browser, with no verdicts or primary button", async () => {
    const { container } = render(<PcFacts />)
    expect(await screen.findByText("Shut down")).toBeTruthy()
    for (const label of ["Page file", "Graphics memory", "Restore point"]) expect(await screen.findByText(label)).toBeTruthy()
    expect(screen.getByText("Sample data, not from this PC")).toBeTruthy()
    expect(screen.getByText(/Lathe does not change it/)).toBeTruthy()
    expect(document.body.textContent).not.toMatch(/\b(healthy|good|bad|score|slow|fast pc)\b/i)
    expect(container.querySelectorAll(".mantine-Button-root:not([data-variant])").length).toBe(0)
  })
  it("leaves a row out when its command is missing, rather than guessing", async () => {
    vi.spyOn(api, "getPageFile").mockRejectedValue(new Error("unknown command"))
    render(<PcFacts />)
    await screen.findByText("Shut down")
    expect(screen.queryByText("Page file")).toBeNull()
    expect(await screen.findByText("One detail could not be read on this PC, so it is left out.")).toBeTruthy()
  })
  it("offers to create a restore point only when the check says none is recent, and creating is a normal button", async () => {
    vi.spyOn(api, "getRestoreCheck").mockResolvedValue({ ...sampleRestoreCheck, state: "none", newest: null, newestDescription: null, ageDays: null, message: "No restore point was found. Make one before changing settings so you can go back.", offerCreate: true })
    const make = vi.spyOn(api, "createRestorePoint").mockResolvedValue()
    render(<PcFacts />)
    fireEvent.click(await screen.findByRole("button", { name: "Create a restore point" }))
    await waitFor(() => expect(make).toHaveBeenCalled())
  })
  it("shows what the last day of graphics memory readings says without naming a program or calling it a leak", async () => {
    vi.spyOn(api, "vramWatchSample").mockResolvedValue({ state: "rising", samples: 40, hours: 6, fromMb: 2000, toMb: 3900, note: "Graphics memory in use rose from about 2000 MB to about 3900 MB over 6 hours. This is for the whole PC: Lathe cannot tell which program holds it." })
    render(<PcFacts />)
    expect(await screen.findByText("Graphics memory, last day")).toBeTruthy()
    expect(screen.getByText(/rose from about 2000 MB to about 3900 MB/)).toBeTruthy()
    expect(document.body.textContent).not.toMatch(/leak|faulty|broken/i)
  })
  it("says it only records while open when there are too few readings", async () => {
    vi.spyOn(api, "vramWatchSample").mockResolvedValue({ state: "notEnough", samples: 2, hours: null, fromMb: null, toMb: null, note: "Not enough readings yet." })
    render(<PcFacts />)
    expect(await screen.findByText("Lathe only records while it is open.")).toBeTruthy()
  })
})
