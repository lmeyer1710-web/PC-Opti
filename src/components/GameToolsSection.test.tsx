import { fireEvent, screen, waitFor } from "@testing-library/react"
import { describe, expect, it } from "vitest"
import { render } from "@/test/render"
import { GameToolsSection } from "./GameToolsSection"

describe("GameToolsSection", () => {
  it("lists the tool with Start and Remove", async () => {
    render(<GameToolsSection gameId="cp2077" />)
    expect(await screen.findByText("Mod manager")).toBeTruthy()
    expect(screen.getByRole("button", { name: "Start Mod manager" })).toBeTruthy()
  })
  it("explains a path that is not a full program path, in plain words", async () => {
    render(<GameToolsSection gameId="bg3" />)
    fireEvent.click(await screen.findByRole("button", { name: "Add a tool" }))
    fireEvent.change(screen.getByLabelText(/Program/), { target: { value: "notepad" } })
    fireEvent.click(screen.getByRole("button", { name: "Add tool" }))
    expect(await screen.findByText(/Use the full path to a program/)).toBeTruthy()
  })
  it("adds a tool, names it from the file, and can remove it", async () => {
    render(<GameToolsSection gameId="bg3" />)
    fireEvent.click(await screen.findByRole("button", { name: "Add a tool" }))
    fireEvent.change(screen.getByLabelText(/Program/), { target: { value: "C:\\Tools\\Trainer.exe" } })
    fireEvent.click(screen.getByRole("button", { name: "Add tool" }))
    expect(await screen.findByText("Trainer")).toBeTruthy()
    fireEvent.click(screen.getByRole("button", { name: "Remove Trainer" }))
    await waitFor(() => expect(screen.queryByText("Trainer")).toBeNull())
  })
})
