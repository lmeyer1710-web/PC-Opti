import { composeStories } from "@storybook/react-vite"
import { fireEvent, screen, within } from "@testing-library/react"
import { describe, expect, it, vi } from "vitest"
import { render } from "@/test/render"
import * as stories from "./ScanResults.stories"

const S = composeStories(stories)
const heads = () => screen.queryAllByRole("heading", { level: 2 }).map((h) => h.textContent)

describe("ScanResults", () => {
  it("puts Claude's opinion above the rule findings, and labels the rest by area", () => {
    render(<S.AfterAScan />)
    expect(heads()).toEqual(["Claude's opinion", "Fixed automatically", "Network", "Stability", "Settings"])
  })
  it("never offers to apply Claude's opinion, only its steps", () => {
    render(<S.AfterAScan />)
    expect(screen.getByRole("button", { name: "Show steps: Wi-Fi drops: probably the adapter's driver" })).toBeTruthy()
    expect(screen.queryByLabelText(/Include fix: Wi-Fi drops: probably/)).toBeNull()
  })
  it("says a setting was wrong without claiming it caused the crash", () => {
    render(<S.AfterAScan />)
    expect(screen.getByText("Wrong settings, not proven causes")).toBeTruthy()
    fireEvent.click(screen.getByText("Crash recording was turned off"))
    expect(screen.getByText(/did not cause any crash/)).toBeTruthy()
  })
  it("shows old and new values for an automatic fix, with Undo and a restart note", () => {
    const onUndo = vi.fn()
    render(<S.AfterAScan onUndo={onUndo} />)
    expect(screen.getByText(/CrashDumpEnabled: 0 → 7. Takes effect after a restart./)).toBeTruthy()
    expect(screen.getAllByText("Fixed for you")).toHaveLength(2)
    fireEvent.click(screen.getByRole("button", { name: "Undo: Crash recording was turned off" }))
    expect(onUndo).toHaveBeenCalledWith("dump")
  })
  it("has one primary button, to review the fixes that are checked", () => {
    const onReview = vi.fn()
    render(<S.AfterAScan onReview={onReview} />)
    fireEvent.click(screen.getByRole("button", { name: "Review 1 fix" }))
    expect(onReview.mock.calls[0][0].map((f: { id: string }) => f.id)).toEqual(["hz"])
  })
  it("lets the person check and uncheck fixes before reviewing", () => {
    render(<S.AfterAScan />)
    fireEvent.click(screen.getByLabelText("Include fix: A graphics timeout override is set"))
    expect(screen.getByRole("button", { name: "Review 2 fixes" })).toBeTruthy()
    fireEvent.click(screen.getByLabelText("Include fix: Display runs at 60 Hz, not 165 Hz"))
    fireEvent.click(screen.getByLabelText("Include fix: A graphics timeout override is set"))
    expect(screen.queryByRole("button", { name: /^Review/ })).toBeNull()
  })
  it("adds a message after the scan when the level is fix and tell me after", () => {
    const onUndoAll = vi.fn()
    render(<S.FixAndTellMe onUndoAll={onUndoAll} />)
    expect(screen.getByText("Fixed 2 things for you")).toBeTruthy()
    fireEvent.click(screen.getByRole("button", { name: "Undo all" }))
    expect(onUndoAll).toHaveBeenCalledWith(["dump", "dns"])
  })
  it("gives automatic-level fixes a checkbox when the level is ask first", () => {
    render(<S.AskFirst />)
    expect(heads()).not.toContain("Fixed automatically")
    expect(screen.getByLabelText("Include fix: Crash recording was turned off")).toBeTruthy()
  })
  it("shows a healthy PC without a findings list", () => {
    const onSaveGood = vi.fn()
    render(<S.HealthyPc onSaveGood={onSaveGood} />)
    expect(screen.getByText(/Nothing wrong found/)).toBeTruthy()
    expect(heads()).toEqual([])
    fireEvent.click(screen.getByRole("button", { name: "Remember this as a good state" }))
    expect(onSaveGood).toHaveBeenCalled()
  })
  it("never counts an unread check as passed, and shows a dash instead of zero", () => {
    render(<S.SomeChecksUnread />)
    expect(screen.getByText("4 checks could not be read")).toBeTruthy()
    expect(screen.getByText("Blue screens: could not be read")).toBeTruthy()
    expect(screen.getByText("–")).toBeTruthy()
    fireEvent.click(screen.getByRole("button", { name: "Show which" }))
    expect(screen.getByText(/The log only goes back 12 days/)).toBeTruthy()
  })
  it("explains a missing Claude key, and a Claude failure, while keeping the rule findings", () => {
    const { unmount } = render(<S.NoClaudeKey />)
    expect(screen.getByText("Everything here was found without Claude")).toBeTruthy()
    expect(heads()).not.toContain("Claude's opinion")
    expect(heads()).toContain("Network")
    unmount()
    render(<S.ClaudeDidNotAnswer />)
    expect(screen.getByText("Claude didn't answer")).toBeTruthy()
    expect(screen.getByRole("button", { name: "Try again" })).toBeTruthy()
  })
  it("says an automatic fix was put back and nothing is half changed", () => {
    render(<S.FixPutBack />)
    expect(screen.getByText("One automatic fix was put back")).toBeTruthy()
    expect(screen.getByText("Put back")).toBeTruthy()
    expect(screen.getByText("The new value did not stick, so the old one was restored.")).toBeTruthy()
  })
  it("holds fixes while a game runs", () => {
    const onResume = vi.fn()
    render(<S.WaitingForAGame onResume={onResume} />)
    expect(heads()).toContain("Will be fixed automatically")
    expect(screen.getByText("2 fixes waiting for your game to close")).toBeTruthy()
    expect(screen.getAllByText("Waiting")).toHaveLength(2)
    fireEvent.click(screen.getByRole("button", { name: "Game closed" }))
    expect(onResume).toHaveBeenCalled()
  })
  it("reports whether earlier fixes worked", () => {
    render(<S.DidItWork />)
    expect(heads()[0]).toBe("Did it work?")
    for (const w of ["No change", "Fixed", "Too early to tell"]) expect(screen.getByText(w)).toBeTruthy()
    const row = screen.getByText("Wi-Fi power saving turned off, 22 December").closest("tr")!
    expect(within(row).getByRole("button", { name: /Undo/ })).toBeTruthy()
  })
  it("shows the notes about fixes, such as the first scan changing nothing", () => {
    render(<S.FirstScanNothingChanged />)
    expect(screen.getByText("About the fixes")).toBeTruthy()
    expect(screen.getByText(/first scan on this PC, so nothing was changed/)).toBeTruthy()
  })
  it("has no notes block when there is nothing to say", () => {
    render(<S.AfterAScan />)
    expect(screen.queryByText("About the fixes")).toBeNull()
  })
  it("shows how a finding was decided only when the scan recorded it", () => {
    const base = S.AfterAScan.args!.report!
    const report = { ...base, findings: base.findings.map((f) => f.id === "hz" ? { ...f, work: { rule: "refresh-low", trigger: "Display runs below its top rate", facts: [{ id: "x", label: "Refresh rate", shows: "60 Hz", happened: null, source: "Display driver", readAt: null }] } } : f) }
    render(<S.AfterAScan report={report} />)
    expect(screen.queryByText("How Lathe decided")).toBeNull()
    fireEvent.click(screen.getByText(base.findings.find((f) => f.id === "hz")!.title))
    expect(screen.getByText("How Lathe decided")).toBeTruthy()
    expect(screen.getByText("Rule: refresh-low")).toBeTruthy()
    expect(screen.getByText("Refresh rate: 60 Hz · read from Display driver")).toBeTruthy()
  })
})

describe("ScanResults ignore", () => {
  it("offers Ignore inside an open finding only where the app can save it", () => {
    const { unmount } = render(<S.AfterAScan />)
    fireEvent.click(screen.getByText("14 Wi-Fi drops in 7 days"))
    expect(screen.queryByText("Ignore this finding")).toBeNull()
    unmount()
    render(<S.AfterAScan onIgnore={vi.fn()} onUnignore={vi.fn()} />)
    expect(screen.queryAllByRole("button", { name: /^Ignore: / })).toHaveLength(0)
    fireEvent.click(screen.getByText("14 Wi-Fi drops in 7 days"))
    expect(screen.getAllByRole("button", { name: "Ignore: 14 Wi-Fi drops in 7 days" })).toHaveLength(1)
  })
})
