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
