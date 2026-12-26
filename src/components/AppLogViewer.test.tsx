import { afterEach, describe, expect, it, vi } from "vitest"
import { fireEvent, screen, waitFor } from "@testing-library/react"
import { render } from "@/test/render"
import { api } from "@/lib/api"
import { AppLogViewer } from "@/components/AppLogViewer"

afterEach(() => vi.restoreAllMocks())

describe("AppLogViewer", () => {
  it("shows the lines, asks for warnings in the last day first, and refilters when the choice changes", async () => {
    const spy = vi.spyOn(api, "appLog").mockResolvedValue([{ at: 1_700_000_000, level: "error", text: "could not write a file" }])
    render(<AppLogViewer />)
    expect(await screen.findByText(/could not write a file/)).toBeTruthy()
    expect(spy).toHaveBeenCalledWith("warn", 24)
    fireEvent.click(screen.getByLabelText("Errors only"))
    await waitFor(() => expect(spy).toHaveBeenLastCalledWith("error", 24))
    fireEvent.click(screen.getByLabelText("All"))
    await waitFor(() => expect(spy).toHaveBeenLastCalledWith("error", null))
  })
  it("says so when there is nothing, and copy and open-folder go through the api with the same filter", async () => {
    vi.spyOn(api, "appLog").mockResolvedValue([])
    const copy = vi.spyOn(api, "copyAppLog").mockResolvedValue("1 INFO a\n")
    const open = vi.spyOn(api, "openLogFolder").mockResolvedValue()
    const write = vi.fn().mockResolvedValue(undefined)
    Object.assign(navigator, { clipboard: { writeText: write } })
    render(<AppLogViewer />)
    expect(await screen.findByText("Nothing logged for this choice.")).toBeTruthy()
    fireEvent.click(screen.getByRole("button", { name: "Copy these lines" }))
    await waitFor(() => expect(write).toHaveBeenCalledWith("1 INFO a\n"))
    expect(copy).toHaveBeenCalledWith("warn", 24)
    fireEvent.click(screen.getByRole("button", { name: "Open the folder" }))
    expect(open).toHaveBeenCalled()
  })
})
