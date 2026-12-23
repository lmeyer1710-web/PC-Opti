import { afterEach, describe, expect, it, vi } from "vitest"
import { api } from "@/lib/api"
import type { ScanOptions } from "@/lib/scan"

const opts: ScanOptions = { symptoms: [], since: "", note: "", deep: false, ai: false, level: "off" }
const tauri = (invoke: (cmd: string) => Promise<unknown>) => { (window as unknown as Record<string, unknown>).__TAURI_INTERNALS__ = { invoke } }
afterEach(() => { delete (window as unknown as Record<string, unknown>).__TAURI_INTERNALS__; vi.restoreAllMocks() })

describe("the real scan in the desktop app", () => {
  it("shows a cancelled scan as a cancel, not as a failure", async () => {
    const ctl = new AbortController()
    const calls: string[] = []
    tauri(async (cmd) => {
      calls.push(cmd)
      if (cmd === "scan_collect") { ctl.abort(); throw "The scan was cancelled. Nothing was changed." }
      return undefined
    })
    await expect(api.runScan(opts, { onStep: () => {}, confirmSend: async () => false, signal: ctl.signal })).rejects.toMatchObject({ name: "AbortError" })
    await vi.waitFor(() => expect(calls).toContain("scan_cancel"))
  })

  it("still reports a real failure", async () => {
    tauri(async () => { throw "The scan script failed." })
    await expect(api.runScan(opts, { onStep: () => {}, confirmSend: async () => false })).rejects.toThrow("The scan script failed.")
  })
})

describe("applying fixes in the desktop app", () => {
  const finding = (id: string, state: string, handling = "auto") => ({ id, area: "Settings", severity: "warn", title: id, line: "", why: "", evidence: [], handling, state, changes: [], restart: true })
  const scanReply = { report: { scannedAt: "now", findings: [finding("svc.disabled", "fixed-auto"), finding("crash.no-evidence", "open")], opinions: [], claude: "off", unchecked: [], changes: [], notEvaluated: 0, passed: 0, partial: false, wifiDrops: null, blueScreens: null, outcomes: [], sentText: "", gameRunning: false }, sentText: null, claudeStatus: "off", fixNotes: ["A game is running."] }

  it("keeps the notes from the end of the scan and no longer forces the report-only level", async () => {
    tauri(async (cmd) => (cmd === "scan_collect" ? scanReply : undefined))
    const r = await api.runScan({ ...opts, level: "auto" }, { onStep: () => {}, confirmSend: async () => false })
    expect(r.fixNotes).toEqual(["A game is running."])
    expect(r.findings[0].state).toBe("fixed-auto")
  })

  it("applies the chosen findings, merges the result into the report and updates the game flag", async () => {
    const calls: [string, unknown][] = []
    tauri(async (cmd, args?: unknown) => {
      calls.push([cmd, args])
      if (cmd === "scan_collect") return structuredClone(scanReply)
      if (cmd === "scan_apply_fixes") return { results: [{ id: "crash.no-evidence", state: "fixed", notes: [] }], gameRunning: false }
      return undefined
    })
    await api.runScan(opts, { onStep: () => {}, confirmSend: async () => false })
    const r = await api.applyScanFixes(["crash.no-evidence"], { createRestorePoint: true })
    expect(calls.find((c) => c[0] === "scan_apply_fixes")?.[1]).toEqual({ ids: ["crash.no-evidence"] })
    expect(r.findings.map((f) => f.state)).toEqual(["fixed-auto", "fixed"])
    expect(r.gameRunning).toBe(false)
  })

  it("undo reopens the finding as a button and asks the backend to revert", async () => {
    const calls: string[] = []
    tauri(async (cmd) => { calls.push(cmd); return cmd === "scan_collect" ? structuredClone(scanReply) : 1 })
    await api.runScan(opts, { onStep: () => {}, confirmSend: async () => false })
    const r = await api.undoScanFix("svc.disabled")
    expect(calls).toContain("scan_undo_fix")
    expect(r.findings[0]).toMatchObject({ state: "open", handling: "ask" })
  })

  it("resuming applies only what was waiting, and reads the saved level from the backend", async () => {
    const calls: [string, unknown][] = []
    tauri(async (cmd, args?: unknown) => {
      calls.push([cmd, args])
      if (cmd === "scan_collect") { const x = structuredClone(scanReply); x.report.findings[1].state = "waiting"; return x }
      if (cmd === "scan_apply_fixes") return { results: [{ id: "crash.no-evidence", state: "fixed", notes: [] }], gameRunning: false }
      if (cmd === "scan_get_level") return "tell"
      return undefined
    })
    await api.runScan(opts, { onStep: () => {}, confirmSend: async () => false })
    await api.resumeScanFixes()
    expect(calls.find((c) => c[0] === "scan_apply_fixes")?.[1]).toEqual({ ids: ["crash.no-evidence"] })
    expect(await api.getScanLevel()).toBe("tell")
  })
})
