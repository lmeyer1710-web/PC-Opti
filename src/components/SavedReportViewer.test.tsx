import { describe, expect, it } from "vitest"
import { fireEvent, screen, waitFor } from "@testing-library/react"
import { render } from "@/test/render"
import { SavedReportViewer } from "@/components/SavedReportViewer"

const pick = (name: string, text: string) => {
  const input = screen.getByLabelText("Choose a saved report") as HTMLInputElement
  const file = new File([text], name, { type: "text/plain" })
  fireEvent.change(input, { target: { files: [file] } })
}

describe("SavedReportViewer", () => {
  it("shows a report as plain text under a banner that says it is not this PC, and closes again", async () => {
    const { container } = render(<SavedReportViewer />)
    expect(container.querySelectorAll(".mantine-Button-root:not([data-variant])").length).toBe(0)
    pick("r.txt", "Lathe support report\nFindings: 1\n<b>not html</b>")
    expect(await screen.findByText("Viewing a saved report, not this PC")).toBeTruthy()
    expect(screen.getByText(/<b>not html<\/b>/)).toBeTruthy()
    expect(container.querySelector("b")).toBeNull()
    fireEvent.click(screen.getByRole("button", { name: "Close the report" }))
    expect(screen.queryByText("Viewing a saved report, not this PC")).toBeNull()
  })
  it("refuses a file that is not a Lathe report and says why", async () => {
    render(<SavedReportViewer />)
    pick("notes.txt", "shopping list")
    await waitFor(() => expect(screen.getByRole("alert").textContent).toMatch(/does not look like a report Lathe made/))
    expect(screen.queryByText("Viewing a saved report, not this PC")).toBeNull()
  })
})
