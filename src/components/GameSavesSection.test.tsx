import { fireEvent, screen, waitFor } from "@testing-library/react"
import { describe, expect, it } from "vitest"
import { render } from "@/test/render"
import { GameSavesSection } from "./GameSavesSection"

describe("GameSavesSection", () => {
  it("shows the save folder, the backups, and says the samples are samples", async () => {
    render(<GameSavesSection gameId="cp2077" gameName="Cyberpunk 2077" />)
    expect(await screen.findByText(/Saved Games/)).toBeTruthy()
    expect(screen.getByText("Sample data, not from this PC")).toBeTruthy()
    expect(screen.getByText("2026-12-20 21:40")).toBeTruthy()
    expect(screen.getByText(/never deletes or changes a save/)).toBeTruthy()
  })
  it("adds a backup when asked", async () => {
    render(<GameSavesSection gameId="cp2077" gameName="Cyberpunk 2077" />)
    fireEvent.click(await screen.findByRole("button", { name: "Back up saves" }))
    await waitFor(() => expect(screen.getAllByRole("button", { name: /^Restore the backup/ }).length).toBeGreaterThan(1))
  })
  it("asks before restoring, and keeps the current saves as a backup", async () => {
    render(<GameSavesSection gameId="cp2077" gameName="Cyberpunk 2077" />)
    fireEvent.click((await screen.findAllByRole("button", { name: /^Restore the backup/ }))[0])
    expect(await screen.findByText(/first keeps what is there now/)).toBeTruthy()
    expect(screen.getAllByRole("button", { name: "Restore" }).length).toBe(1)
  })
})
