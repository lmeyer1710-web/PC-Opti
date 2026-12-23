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
  it("marks a tool whose file is gone, refuses to start it, and still lets you edit or remove it", async () => {
    render(<GameToolsSection gameId="cp2077" />)
    expect(await screen.findByText("Old trainer")).toBeTruthy()
    expect(screen.getByText("File not found")).toBeTruthy()
    expect((screen.getByRole("button", { name: "Start Old trainer" }) as HTMLButtonElement).disabled).toBe(true)
    expect((screen.getByRole("button", { name: "Start Mod manager" }) as HTMLButtonElement).disabled).toBe(false)
    expect(screen.getByRole("button", { name: "Edit Old trainer" })).toBeTruthy()
    expect(screen.getByRole("button", { name: "Remove Old trainer" })).toBeTruthy()
  })
  it("edits the path of a tool, which clears the missing mark", async () => {
    render(<GameToolsSection gameId="cp2077" />)
    fireEvent.click(await screen.findByRole("button", { name: "Edit Old trainer" }))
    expect((screen.getByLabelText(/Program/) as HTMLInputElement).value).toBe("D:\\Old\\trainer.exe")
    fireEvent.change(screen.getByLabelText(/Program/), { target: { value: "E:\\New\\trainer.exe" } })
    fireEvent.click(screen.getByRole("button", { name: "Save changes" }))
    await waitFor(() => expect(screen.queryByText("File not found")).toBeNull())
    expect(screen.getByText("E:\\New\\trainer.exe")).toBeTruthy()
    expect(screen.getAllByText("Old trainer")).toHaveLength(1)
  })
  it("explains a bad path while editing, and Cancel leaves the entry as it was", async () => {
    render(<GameToolsSection gameId="cp2077" />)
    fireEvent.click(await screen.findByRole("button", { name: "Edit Mod manager" }))
    fireEvent.change(screen.getByLabelText(/Program/), { target: { value: "notepad" } })
    fireEvent.click(screen.getByRole("button", { name: "Save changes" }))
    expect(await screen.findByText(/Use the full path to a program/)).toBeTruthy()
    fireEvent.click(screen.getByRole("button", { name: "Cancel" }))
    expect(screen.getByText("C:\\Tools\\Vortex\\Vortex.exe")).toBeTruthy()
  })
})
