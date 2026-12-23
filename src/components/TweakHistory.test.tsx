import { fireEvent, screen } from "@testing-library/react"
import { describe, expect, it, vi } from "vitest"
import { render } from "@/test/render"
import { TweakHistory } from "./TweakHistory"

const v = (undoRecord: string, undone = false) => ({ undoRecord, target: "HKCU\\A\\B\\C\\Name", from: "1", to: "0", undone })

describe("TweakHistory", () => {
  it("shows the tweak's name, falls back to its id and reverts one value by its undo record", () => {
    const onRevert = vi.fn()
    render(<TweakHistory names={{ hags: "GPU scheduling" }} onRevert={onRevert} items={[
      { tweakId: "hags", time: "2026-12-18 02:10:51", kind: "registry", undone: "none", values: [v("r1")] },
      { tweakId: "other", time: "2026-12-17 02:10:51", kind: "registry", undone: "some", values: [v("r2", true), v("r3")] },
    ]} />)
    expect(screen.getByText("GPU scheduling")).toBeTruthy()
    expect(screen.getByText("other")).toBeTruthy()
    expect(screen.getByText(/Partly undone/)).toBeTruthy()
    expect(screen.getAllByText("Undone")).toHaveLength(1)
    fireEvent.click(screen.getAllByRole("button", { name: "Revert" })[0])
    expect(onRevert).toHaveBeenCalledWith("r1")
    expect(screen.getAllByRole("button", { name: "Revert" })).toHaveLength(2)
  })
  it("says so when nothing has been changed", () => {
    render(<TweakHistory names={{}} onRevert={() => {}} items={[]} />)
    expect(screen.getByText("Lathe has not changed anything on this PC yet.")).toBeTruthy()
  })
})
