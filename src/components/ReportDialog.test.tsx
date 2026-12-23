import { fireEvent, screen, waitFor } from "@testing-library/react"
import { describe, expect, it, vi } from "vitest"
import { render } from "@/test/render"
import { ReportDialog } from "./ReportDialog"

describe("ReportDialog", () => {
  it("shows the report first, then saves it in the chosen format and says where", async () => {
    const getText = vi.fn(async (f: string) => (f === "md" ? "# Report" : "<h1>Report</h1>"))
    const onSave = vi.fn(async () => "C:\\Users\\x\\Downloads\\Lathe-scan-report.html")
    render(<ReportDialog opened onClose={vi.fn()} getText={getText} onSave={onSave} />)
    await waitFor(() => expect(screen.getByLabelText("Report text").textContent).toBe("# Report"))
    fireEvent.click(screen.getByText("HTML"))
    await waitFor(() => expect(screen.getByLabelText("Report text").textContent).toBe("<h1>Report</h1>"))
    fireEvent.click(screen.getByRole("button", { name: "Save to Downloads" }))
    await waitFor(() => expect(screen.getByRole("status").textContent).toContain("Lathe-scan-report.html"))
    expect(onSave).toHaveBeenCalledWith("html")
  })
  it("says what went wrong and offers nothing to save", async () => {
    render(<ReportDialog opened onClose={vi.fn()} getText={async () => { throw new Error("There is no scan to report on. Run a scan first.") }} onSave={vi.fn()} />)
    await waitFor(() => expect(screen.getByRole("alert").textContent).toContain("no scan to report on"))
    expect((screen.getByRole("button", { name: "Save to Downloads" }) as HTMLButtonElement).disabled).toBe(true)
  })
  it("says the text goes nowhere by itself and has one primary button", async () => {
    render(<ReportDialog opened onClose={vi.fn()} getText={async () => "x"} onSave={vi.fn()} />)
    expect(screen.getByText(/does not send it anywhere/)).toBeTruthy()
    expect(screen.getAllByRole("button", { name: "Save to Downloads" })).toHaveLength(1)
  })
})
