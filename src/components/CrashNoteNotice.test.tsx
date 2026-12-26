import { describe, expect, it, vi } from "vitest"
import { fireEvent, screen, waitFor } from "@testing-library/react"
import { render } from "@/test/render"
import { CrashNoteNotice } from "@/components/CrashNoteNotice"
import { api } from "@/lib/api"

const TEXT = "Lathe crash note\nLathe 0.9.5 stopped by itself at 2026-12-23 13:20.\nWhere in Lathe: src-tauri/src/scan.rs"

describe("CrashNoteNotice", () => {
  it("shows nothing when there is no note", () => {
    render(<CrashNoteNotice note={null} />)
    expect(screen.queryByText("Lathe stopped by itself last time")).toBeNull()
  })
  it("offers the note, says nothing was sent, and has no primary button", () => {
    const { container } = render(<CrashNoteNotice note={TEXT} />)
    expect(screen.getByText("Lathe stopped by itself last time")).toBeTruthy()
    expect(screen.getByText(/Nothing was sent anywhere/)).toBeTruthy()
    expect(container.querySelectorAll(".mantine-Button-root:not([data-variant])").length).toBe(0)
    expect(screen.queryByText(/src-tauri\/src\/scan.rs/)).toBeNull()
    fireEvent.click(screen.getByRole("button", { name: "Read the note" }))
    expect(screen.getByText(/src-tauri\/src\/scan.rs/)).toBeTruthy()
  })
  it("puts the note away and hides the notice", async () => {
    const dismiss = vi.spyOn(api, "crashNoteDismiss").mockResolvedValue()
    render(<CrashNoteNotice note={TEXT} />)
    fireEvent.click(screen.getByRole("button", { name: "Put the note away" }))
    await waitFor(() => expect(dismiss).toHaveBeenCalled())
    expect(screen.queryByText("Lathe stopped by itself last time")).toBeNull()
  })
  it("asks the app for a note when none is given, and shows nothing in the browser", async () => {
    const ask = vi.spyOn(api, "crashNotePending")
    render(<CrashNoteNotice />)
    await waitFor(() => expect(ask).toHaveBeenCalled())
    expect(screen.queryByText("Lathe stopped by itself last time")).toBeNull()
  })
})
