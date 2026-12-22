import { composeStories } from "@storybook/react-vite"
import { fireEvent, screen, waitFor } from "@testing-library/react"
import { describe, expect, it, vi } from "vitest"
import { render } from "@/test/render"
import * as stories from "./UpgradePreview.stories"

const { Default, GameRunning } = composeStories(stories)

describe("UpgradePreview", () => {
  it("shows old and new version, both hashes, and where the backup goes, before anything changes", async () => {
    render(<Default />)
    expect(await screen.findByText(/Now 3\.5\.10 \(hash aaaaaaaaaaaa\)/)).toBeTruthy()
    expect(screen.getByText(/To 3\.7\.10 \(hash bbbbbbbbbbbb\)/)).toBeTruthy()
    expect(screen.getByText(/Backup goes to %LOCALAPPDATA%/)).toBeTruthy()
  })
  it("makes no promise about speed or quality", async () => {
    render(<Default />)
    expect(await screen.findByText(/makes no promise about speed or quality/)).toBeTruthy()
  })
  it("replaces only the ticked files, after one confirm", async () => {
    const onApply = vi.fn(async (_g: unknown, _f: string[]) => {})
    render(<Default onApply={onApply} />)
    fireEvent.click(await screen.findByRole("button", { name: "Replace 1 file" }))
    await waitFor(() => expect(onApply).toHaveBeenCalled())
    expect(onApply.mock.calls[0][1]).toEqual(["nvngx_dlss.dll"])
  })
  it("cannot replace anything while the game runs", async () => {
    render(<GameRunning />)
    expect(await screen.findByText("Close the game first")).toBeTruthy()
    expect((screen.getByRole("button", { name: "Replace 1 file" }) as HTMLButtonElement).disabled).toBe(true)
  })
})
