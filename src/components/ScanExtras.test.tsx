import { fireEvent, screen } from "@testing-library/react"
import { describe, expect, it } from "vitest"
import { render } from "@/test/render"
import { signatureText } from "@/lib/extras"
import { ScanExtras } from "./ScanExtras"

describe("ScanExtras", () => {
  it("is labelled sample data in the browser and lists startup programs with who signed them, no verdict", async () => {
    render(<ScanExtras />)
    expect((await screen.findAllByText("Sample data, not from this PC")).length).toBeGreaterThan(0)
    fireEvent.click(await screen.findByRole("button", { name: /Programs that start with Windows \(3\)/ }))
    expect(screen.getByText("Signed by Valve Corporation")).toBeTruthy()
    expect(screen.getByText("No signature in the file")).toBeTruthy()
    expect(screen.getByText(/not necessarily a problem/)).toBeTruthy()
  })
  it("lists the reliability days and shows the parts of the PC", async () => {
    render(<ScanExtras />)
    fireEvent.click(await screen.findByRole("button", { name: "Windows reliability history" }))
    expect(screen.getByText("Day")).toBeTruthy()
    expect(await screen.findByText("Parts of this PC")).toBeTruthy()
    expect(screen.getByText("NVIDIA GeForce RTX 4070")).toBeTruthy()
  })
  it("says what each signature state means in plain words", () => {
    const e = { name: "A", program: "a.exe", from: "HKCU Run", publisher: null }
    expect(signatureText({ ...e, signature: "embedded" })).toBe("Signed")
    expect(signatureText({ ...e, signature: "none" })).toBe("No signature in the file")
    expect(signatureText({ ...e, signature: "missing" })).toBe("File not found")
    expect(signatureText({ ...e, signature: "unknown" })).toBe("Not checked")
  })
})
