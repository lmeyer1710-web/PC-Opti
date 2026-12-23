import { composeStories } from "@storybook/react-vite"
import { fireEvent, screen, waitFor } from "@testing-library/react"
import { describe, expect, it, vi } from "vitest"
import { render } from "@/test/render"
import { notifications } from "@mantine/notifications"
import { api } from "@/lib/api"
import * as stories from "./ChangeDialog.stories"
import type { ConfirmOptions } from "./ChangeDialog"

const { RegistryChange, Restart } = composeStories(stories)

describe("ChangeDialog", () => {
  it("has 'Create restore point first' checked by default", () => {
    render(<RegistryChange />)
    expect((screen.getByLabelText("Create restore point first") as HTMLInputElement).checked).toBe(true)
  })
  it("passes the restore point choice to onConfirm", async () => {
    const onConfirm = vi.fn(async (_opts: ConfirmOptions) => {})
    render(<RegistryChange onConfirm={onConfirm} />)
    fireEvent.click(screen.getByLabelText("Create restore point first"))
    fireEvent.click(screen.getByRole("button", { name: "Apply 1" }))
    await waitFor(() => expect(onConfirm).toHaveBeenCalled())
    expect(onConfirm.mock.calls[0][0]).toMatchObject({ createRestorePoint: false })
  })
  it("hides the restore point option for actions that write nothing", () => {
    render(<Restart />)
    expect(screen.queryByLabelText("Create restore point first")).toBeNull()
  })
  it("starts unticked when Settings says no restore point, and the person can still tick it for this change", async () => {
    const s = await api.getSettings()
    await api.saveSettings({ ...s, restorePointFirst: false })
    try {
      render(<RegistryChange />)
      await waitFor(() => expect((screen.getByLabelText("Create restore point first") as HTMLInputElement).checked).toBe(false))
      fireEvent.click(screen.getByLabelText("Create restore point first"))
      expect((screen.getByLabelText("Create restore point first") as HTMLInputElement).checked).toBe(true)
    } finally {
      await api.saveSettings(s)
    }
  })
  it("says plainly when the change failed and stays open so it can be tried again", async () => {
    const show = vi.spyOn(notifications, "show").mockImplementation(() => "x")
    const onConfirm = vi.fn(async (_opts: ConfirmOptions) => { throw new Error("Lathe could not make a restore point first, so nothing was changed.") })
    render(<RegistryChange onConfirm={onConfirm} />)
    fireEvent.click(screen.getByRole("button", { name: "Apply 1" }))
    await waitFor(() => expect(onConfirm).toHaveBeenCalled())
    await waitFor(() => expect(show).toHaveBeenCalledWith(expect.objectContaining({ message: expect.stringMatching(/nothing was changed/i) })))
    show.mockRestore()
    expect(screen.getByRole("button", { name: "Apply 1" })).toBeTruthy()
  })
})
