import type { ReactElement } from "react"
import { fireEvent, screen, waitFor } from "@testing-library/react"
import { describe, expect, it, vi } from "vitest"
import globalCss from "@/global.css?raw"
import { focusRingProblems, keyboardProblems } from "@/test/keyboard"
import { render } from "@/test/render"
import { ChangeDialog } from "@/components/ChangeDialog"
import { DataExportDialog } from "@/components/DataExportDialog"
import { Benchmarks } from "@/screens/Benchmarks"
import { Fans } from "@/screens/Fans"
import { Health } from "@/screens/Health"
import { Optimizations } from "@/screens/Optimizations"
import { Overview } from "@/screens/Overview"
import { Profiles } from "@/screens/Profiles"
import { Radar } from "@/screens/Radar"
import { RestoreLog } from "@/screens/RestoreLog"
import { SettingsScreen } from "@/screens/Settings"
import { Sonar } from "@/screens/Sonar"

const settle = () => new Promise((r) => setTimeout(r, 400))

describe("the checker itself", () => {
  const html = (s: string) => { const d = document.createElement("div"); d.innerHTML = s; document.body.appendChild(d); return d }
  it("flags a click handler on a plain div, a positive tabindex and a hidden control that takes focus", () => {
    const d = html(`<div role="button">x</div><button tabindex="3">b</button><div aria-hidden="true"><button>h</button></div><button tabindex="-1">skip</button>`)
    const found = keyboardProblems(d).join("\n")
    expect(found).toContain("Cannot be reached with Tab")
    expect(found).toContain("Positive tabindex")
    expect(found).toContain("still takes focus")
    expect(found).toContain("Skipped by Tab")
  })
  it("lets arrow-key groups and disabled buttons through", () => {
    const d = html(`<div role="tablist"><button role="tab" tabindex="-1">a</button><button role="tab" tabindex="0">b</button></div><button disabled tabindex="-1">d</button>`)
    expect(keyboardProblems(d)).toEqual([])
  })
  it("flags a removed focus ring unless something replaces it", () => {
    expect(focusRingProblems("a:focus { outline: none; }")).toHaveLength(1)
    expect(focusRingProblems("a:focus-visible { outline: none; box-shadow: 0 0 0 2px red; }")).toEqual([])
    expect(focusRingProblems("a:focus { outline: 2px solid red; }")).toEqual([])
  })
})

describe("every screen can be used with the keyboard alone", () => {
  const screens: [string, () => ReactElement][] = [
    ["Home", () => <Overview />], ["Health check", () => <Health />], ["Optimizations", () => <Optimizations />],
    ["Benchmarks", () => <Benchmarks />], ["Fans", () => <Fans />], ["Wi-Fi radar", () => <Radar />], ["Desk sonar", () => <Sonar />],
    ["Games", () => <Profiles />], ["Restore & log", () => <RestoreLog />], ["Settings", () => <SettingsScreen />],
  ]
  for (const [name, el] of screens) {
    it(name, async () => {
      const { container } = render(el())
      await settle()
      await waitFor(() => expect(container.firstChild).toBeTruthy())
      expect(keyboardProblems(container)).toEqual([])
    })
  }
  it("the stylesheet never removes the focus ring without giving one back", () => {
    expect(focusRingProblems(globalCss)).toEqual([])
  })
})

describe("Escape closes a dialog and nothing is trapped behind it", () => {
  it("the change dialog", async () => {
    const onClose = vi.fn()
    render(<ChangeDialog opened onClose={onClose} title="Change things" description="d" changes={[]} confirmLabel="Go" onConfirm={async () => {}} />)
    const dialog = await screen.findByRole("dialog")
    fireEvent.keyDown(dialog, { key: "Escape" })
    await waitFor(() => expect(onClose).toHaveBeenCalled())
  })
  it("the export dialog", async () => {
    const onClose = vi.fn()
    render(<DataExportDialog opened onClose={onClose} getText={async () => "x"} onSave={async (_f, p) => p} />)
    const dialog = await screen.findByRole("dialog")
    fireEvent.keyDown(dialog, { key: "Escape" })
    await waitFor(() => expect(onClose).toHaveBeenCalled())
  })
})
