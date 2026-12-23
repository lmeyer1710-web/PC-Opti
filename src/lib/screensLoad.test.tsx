import { afterEach, describe, expect, it, vi } from "vitest"
import { cleanup, render, screen, waitFor } from "@testing-library/react"
import { MantineProvider } from "@mantine/core"
import { theme } from "@/theme"
import type { ScreenId } from "@/lib/nav"

// Desktop smoke test: every screen in the sidebar opens in the desktop app without crashing, without the
// browser's sample-data badge, when the backend has nothing to report (every command answers with an empty list).
// noMock.test.tsx checks that sample data never leaks; this checks that the screens still stand.

const answer = vi.fn(async (_cmd: string): Promise<unknown> => [])
vi.mock("@tauri-apps/api/core", () => ({ invoke: (cmd: string) => answer(cmd) }))
// The desktop app also listens for events from the backend; there is no backend here, so listening does nothing.
vi.mock("@tauri-apps/api/event", () => ({ listen: async () => () => {} }))

const SCREENS: ScreenId[] = ["overview", "health", "optimizations", "benchmarks", "profiles", "upgrades", "fans", "radar", "sonar", "restore", "settings"]

afterEach(() => {
  cleanup()
  delete (window as unknown as Record<string, unknown>).__TAURI_INTERNALS__
  window.localStorage.clear()
  vi.restoreAllMocks()
  answer.mockReset()
})

async function open(id: ScreenId) {
  ;(window as unknown as Record<string, unknown>).__TAURI_INTERNALS__ = {}
  window.localStorage.setItem("pcopti.welcomed", "yes")
  window.location.hash = `#/${id}`
  const { App } = await import("@/App")
  const errors: unknown[][] = []
  vi.spyOn(console, "error").mockImplementation((...a: unknown[]) => { errors.push(a) })
  render(<MantineProvider theme={theme} forceColorScheme="dark"><App /></MantineProvider>)
  // The sidebar is part of the same tree as the screen: if the screen crashed, React unmounts all of it.
  await waitFor(() => expect(screen.getByText("Lathe")).toBeTruthy())
  await new Promise((r) => setTimeout(r, 50))
  expect(screen.getByText("Lathe")).toBeTruthy()
  expect(screen.queryByText("Sample data")).toBeNull()
  expect(screen.queryByText(/Mock data/)).toBeNull()
  const crash = errors.find((e) => /The above error occurred|Uncaught|Cannot read|is not a function|is not iterable/.test(String(e[0]) + String(e[1] ?? "")))
  expect(crash, `console error on #/${id}: ${String(crash?.[0]).slice(0, 200)}`).toBeUndefined()
}

describe("every screen opens in the desktop app", () => {
  for (const id of SCREENS) {
    it(`${id}: backend has nothing to report`, async () => {
      answer.mockImplementation(async () => [])
      await open(id)
    })
  }
})
