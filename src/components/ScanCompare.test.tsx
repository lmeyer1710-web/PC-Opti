import { describe, expect, it } from "vitest"
import { fireEvent, screen, waitFor } from "@testing-library/react"
import { render } from "@/test/render"
import { ScanCompare } from "@/components/ScanCompare"
import { sampleScans } from "@/lib/history"

describe("ScanCompare", () => {
  it("compares the latest two scans and says what is new, no longer found and changed, with the limit stated", async () => {
    render(<ScanCompare scans={sampleScans} />)
    expect(await screen.findByText("1 new, 1 no longer found, 1 changed.")).toBeTruthy()
    expect(screen.getByText("The disk reported read errors")).toBeTruthy()
    expect(screen.getByText("2 records then, 5 records now")).toBeTruthy()
    expect(screen.getByText(/does not prove the cause is gone/)).toBeTruthy()
  })
  it("says a scan without saved findings can't be compared, rather than showing no findings", async () => {
    render(<ScanCompare scans={sampleScans} />)
    await screen.findByText("1 new, 1 no longer found, 1 changed.")
    fireEvent.change(screen.getByLabelText("Scan"), { target: { value: sampleScans[2].takenAt } })
    await waitFor(() => expect(screen.getByText(/saved before findings were kept/)).toBeTruthy())
    expect(screen.queryByText("New")).toBeNull()
  })
  it("asks for two different scans, and has no primary button", async () => {
    const { container } = render(<ScanCompare scans={sampleScans} />)
    await screen.findByText("1 new, 1 no longer found, 1 changed.")
    fireEvent.change(screen.getByLabelText("Scan"), { target: { value: sampleScans[0].takenAt } })
    expect(await screen.findByText("Pick two different scans.")).toBeTruthy()
    expect(container.querySelectorAll(".mantine-Button-root:not([data-variant])").length).toBe(0)
  })
  it("needs two saved scans", () => {
    render(<ScanCompare scans={sampleScans.slice(0, 1)} />)
    expect(screen.getByText(/needs two saved scans/)).toBeTruthy()
  })
})
