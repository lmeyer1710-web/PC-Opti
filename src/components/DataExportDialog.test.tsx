import { fireEvent, screen, waitFor } from "@testing-library/react"
import { describe, expect, it, vi } from "vitest"
import { render } from "@/test/render"
import { DataExportDialog } from "./DataExportDialog"

describe("DataExportDialog", () => {
  it("shows the export first, then saves it to the named file in the chosen format", async () => {
    const getText = vi.fn(async (f: string) => (f === "json" ? "{\"a\":1}" : "a\n1"))
    const onSave = vi.fn(async (_f: string, p: string) => p)
    render(<DataExportDialog opened onClose={vi.fn()} getText={getText} onSave={onSave} />)
    await waitFor(() => expect(screen.getByLabelText("Export text").textContent).toBe("{\"a\":1}"))
    fireEvent.click(screen.getByText("CSV"))
    await waitFor(() => expect(screen.getByLabelText("Export text").textContent).toBe("a\n1"))
    const save = screen.getByRole("button", { name: "Save to file" }) as HTMLButtonElement
    expect(save.disabled).toBe(true)
    fireEvent.change(screen.getByLabelText(/Save to this file/), { target: { value: "  C:\\Users\\x\\Documents\\d.csv " } })
    fireEvent.click(screen.getByRole("button", { name: "Save to file" }))
    await waitFor(() => expect(screen.getByRole("status").textContent).toContain("d.csv"))
    expect(onSave).toHaveBeenCalledWith("csv", "C:\\Users\\x\\Documents\\d.csv")
  })
  it("shows the refusal in plain words and keeps the dialog open", async () => {
    const onSave = vi.fn(async () => { throw new Error("That file already exists. Pick a new name.") })
    render(<DataExportDialog opened onClose={vi.fn()} getText={async () => "x"} onSave={onSave} />)
    await waitFor(() => expect(screen.getByLabelText("Export text").textContent).toBe("x"))
    fireEvent.change(screen.getByLabelText(/Save to this file/), { target: { value: "C:\\a.json" } })
    fireEvent.click(screen.getByRole("button", { name: "Save to file" }))
    await waitFor(() => expect(screen.getByRole("alert").textContent).toContain("already exists"))
  })
  it("says nothing is sent and has one primary button", async () => {
    render(<DataExportDialog opened onClose={vi.fn()} getText={async () => "x"} onSave={vi.fn()} />)
    expect(screen.getByText(/does not send it anywhere/)).toBeTruthy()
    expect(screen.getAllByRole("button", { name: "Save to file" })).toHaveLength(1)
  })
})
