import { fireEvent, screen } from "@testing-library/react"
import { describe, expect, it, vi } from "vitest"
import { api } from "@/lib/api"
import { render } from "@/test/render"
import { SettingsShortcuts } from "./SettingsShortcuts"

describe("SettingsShortcuts", () => {
  it("lists the six pages as plain buttons, none of them primary", async () => {
    render(<SettingsShortcuts />)
    expect(await screen.findByRole("button", { name: "Open Game Mode" })).toBeTruthy()
    expect(screen.getAllByRole("button").length).toBe(6)
    expect(document.querySelectorAll(".mantine-Button-root:not([data-variant])").length).toBe(0)
  })
  it("sends only the page id, and in the browser the call says it needs the desktop app", async () => {
    const spy = vi.spyOn(api, "openSettingsPage")
    render(<SettingsShortcuts />)
    fireEvent.click(await screen.findByRole("button", { name: "Open Storage" }))
    expect(spy).toHaveBeenCalledWith("storage")
    await expect(api.openSettingsPage("storage")).rejects.toThrow(/only in the desktop app/)
  })
})
