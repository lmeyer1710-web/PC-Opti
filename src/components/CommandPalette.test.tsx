import { fireEvent, screen, waitFor } from "@testing-library/react"
import { beforeEach, describe, expect, it, vi } from "vitest"
import { api } from "@/lib/api"
import { render } from "@/test/render"
import { CommandPalette } from "@/components/CommandPalette"

const open = () => fireEvent.keyDown(document.body, { key: "k", ctrlKey: true })
const box = () => screen.getByRole("combobox", { name: "Search screens and games" })

beforeEach(() => { localStorage.clear(); window.location.hash = "#/overview" })

describe("CommandPalette", () => {
  it("opens with Ctrl+K, labelled, with the screens listed", async () => {
    render(<CommandPalette />)
    expect(screen.queryByRole("combobox")).toBeNull()
    open()
    expect(await screen.findByRole("combobox", { name: "Search screens and games" })).toBeTruthy()
    expect(screen.getByRole("listbox", { name: "Results" })).toBeTruthy()
    expect(screen.getByRole("option", { name: /^Health check, Scan this PC, screen/ })).toBeTruthy()
  })
  it("moves with the arrow keys, tells the screen reader which result is active, and Enter goes there", async () => {
    render(<CommandPalette />)
    open()
    const input = await screen.findByRole("combobox")
    fireEvent.change(input, { target: { value: "health" } })
    const first = screen.getAllByRole("option")[0]
    expect(input.getAttribute("aria-activedescendant")).toBe(first.id)
    fireEvent.keyDown(input, { key: "Enter" })
    expect(window.location.hash).toBe("#/health")
    await waitFor(() => expect(screen.queryByRole("combobox")).toBeNull())
  })
  it("ArrowDown picks the next result and ArrowUp stops at the first", async () => {
    render(<CommandPalette />)
    open()
    const input = await screen.findByRole("combobox")
    const opts = screen.getAllByRole("option")
    fireEvent.keyDown(input, { key: "ArrowDown" })
    expect(input.getAttribute("aria-activedescendant")).toBe(opts[1].id)
    fireEvent.keyDown(input, { key: "ArrowUp" }); fireEvent.keyDown(input, { key: "ArrowUp" })
    expect(input.getAttribute("aria-activedescendant")).toBe(opts[0].id)
  })
  it("finds a game by name and opens the Games screen on it", async () => {
    vi.spyOn(api, "getGames").mockResolvedValue([{ id: "steam:1", name: "Half-Life 2", store: "Steam" }] as never)
    render(<CommandPalette />)
    open()
    fireEvent.change(await screen.findByRole("combobox"), { target: { value: "half" } })
    fireEvent.click(await screen.findByRole("option", { name: /^Half-Life 2/ }))
    expect(window.location.hash).toBe("#/profiles?focus=steam%3A1")
    vi.restoreAllMocks()
  })
  it("lists what was opened last first, kept only on this PC", async () => {
    render(<CommandPalette />)
    open()
    fireEvent.change(await screen.findByRole("combobox"), { target: { value: "settings" } })
    fireEvent.keyDown(box(), { key: "Enter" })
    await waitFor(() => expect(screen.queryByRole("combobox")).toBeNull())
    open()
    await screen.findByRole("combobox")
    expect(screen.getByText("Recent")).toBeTruthy()
    expect(screen.getAllByRole("option")[0].textContent).toMatch(/^Settings/)
  })
  it("says so when nothing matches", async () => {
    render(<CommandPalette />)
    open()
    fireEvent.change(await screen.findByRole("combobox"), { target: { value: "zzzzqq" } })
    expect(screen.getByText(/Nothing matches/)).toBeTruthy()
    expect(screen.queryAllByRole("option")).toHaveLength(0)
  })
  it("says games could not be read, and still lists the screens", async () => {
    vi.spyOn(api, "getGames").mockRejectedValue(new Error("no"))
    render(<CommandPalette />)
    open()
    expect(await screen.findByText("Your games could not be read, so only screens are listed.")).toBeTruthy()
    expect(screen.getAllByRole("option").length).toBeGreaterThan(0)
    vi.restoreAllMocks()
  })
  it("closes with Escape", async () => {
    render(<CommandPalette />)
    open()
    const input = await screen.findByRole("combobox")
    fireEvent.keyDown(input, { key: "Escape" })
    await waitFor(() => expect(screen.queryByRole("combobox")).toBeNull())
  })
})
