import { composeStories } from "@storybook/react-vite"
import { fireEvent, screen, waitFor } from "@testing-library/react"
import { describe, expect, it, vi } from "vitest"
import { render } from "@/test/render"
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
})
