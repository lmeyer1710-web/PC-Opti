import { act, fireEvent, screen } from "@testing-library/react"
import { readFileSync } from "node:fs"
import { beforeEach, describe, expect, it, vi } from "vitest"
import { render } from "@/test/render"
import { sonarEngine, SonarError, type SonarEngine } from "@/lib/sonarAudio"
import type { SonarFrame } from "@/lib/sonar"
import { Sonar } from "./Sonar"

let onFrames: (f: SonarFrame[]) => void = () => {}
const stop = vi.fn()
const fake = (fail?: SonarError): SonarEngine => ({
  start: vi.fn(async (cb) => { if (fail) throw fail; onFrames = cb }),
  stop,
  setVolume: vi.fn(),
})
const quiet = (n: number): SonarFrame[] => Array.from({ length: n }, () => ({ carrierDb: -25, motion: 0.0003 }))
const busy = (n: number): SonarFrame[] => Array.from({ length: n }, () => ({ carrierDb: -25, motion: 0.2 }))

beforeEach(() => { vi.restoreAllMocks(); stop.mockClear() })

describe("Desk sonar", () => {
  it("can't be started until the person agrees to the microphone and speaker use", () => {
    vi.spyOn(sonarEngine, "create").mockReturnValue(fake())
    render(<Sonar />)
    expect(screen.getByText("Experimental")).toBeTruthy()
    expect((screen.getByRole("button", { name: "Start sonar" }) as HTMLButtonElement).disabled).toBe(true)
    fireEvent.click(screen.getByRole("checkbox"))
    expect((screen.getByRole("button", { name: "Start sonar" }) as HTMLButtonElement).disabled).toBe(false)
  })

  it("learns the quiet room, then says someone is here, with a stop button and mic badge always shown", async () => {
    vi.spyOn(sonarEngine, "create").mockReturnValue(fake())
    render(<Sonar />)
    fireEvent.click(screen.getByRole("checkbox"))
    await act(async () => { fireEvent.click(screen.getByRole("button", { name: "Start sonar" })) })
    expect(screen.getByText("Microphone in use")).toBeTruthy()
    act(() => onFrames(quiet(40)))
    expect(await screen.findByText(/Learning your quiet room/)).toBeTruthy()
    act(() => onFrames(quiet(60)))
    expect(await screen.findByText("Nobody near")).toBeTruthy()
    act(() => onFrames(busy(20)))
    expect(await screen.findByText("Someone is here")).toBeTruthy()
    expect(screen.getByRole("button", { name: "Stop" })).toBeTruthy()
  })

  it("stops the tone and the microphone on Stop and when the screen closes", async () => {
    vi.spyOn(sonarEngine, "create").mockReturnValue(fake())
    const { unmount } = render(<Sonar />)
    fireEvent.click(screen.getByRole("checkbox"))
    await act(async () => { fireEvent.click(screen.getByRole("button", { name: "Start sonar" })) })
    fireEvent.click(screen.getByRole("button", { name: "Stop" }))
    expect(stop).toHaveBeenCalledTimes(1)
    expect(screen.queryByText("Microphone in use")).toBeNull()
    await act(async () => { fireEvent.click(screen.getByRole("button", { name: "Start sonar" })) })
    unmount()
    expect(stop).toHaveBeenCalledTimes(2)
  })

  it("explains a refused microphone and never claims to be listening", async () => {
    vi.spyOn(sonarEngine, "create").mockReturnValue(fake(new SonarError("denied", "no")))
    render(<Sonar />)
    fireEvent.click(screen.getByRole("checkbox"))
    await act(async () => { fireEvent.click(screen.getByRole("button", { name: "Start sonar" })) })
    expect(await screen.findByText(/The microphone is blocked/)).toBeTruthy()
    expect(screen.queryByText("Microphone in use")).toBeNull()
  })

  it("says no signal, not nobody, when the tone can't be heard", async () => {
    vi.spyOn(sonarEngine, "create").mockReturnValue(fake())
    render(<Sonar />)
    fireEvent.click(screen.getByRole("checkbox"))
    await act(async () => { fireEvent.click(screen.getByRole("button", { name: "Start sonar" })) })
    act(() => onFrames(Array.from({ length: 6 }, () => ({ carrierDb: -90, motion: 0 }))))
    expect(await screen.findByText("No signal")).toBeTruthy()
    expect(screen.queryByText("Nobody near")).toBeNull()
  })
})

describe("Desk sonar privacy", () => {
  it("never records or sends what the microphone hears", () => {
    for (const f of ["src/lib/sonarAudio.ts", "src/lib/sonar.ts", "src/screens/Sonar.tsx"]) {
      const src = readFileSync(f, "utf8").replace(/\/\/.*$/gm, "")
      expect(src).not.toMatch(/MediaRecorder|fetch\(|XMLHttpRequest|WebSocket|localStorage|sendBeacon|invoke\(/)
    }
  })
})
