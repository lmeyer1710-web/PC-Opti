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
})
