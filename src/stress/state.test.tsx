import { describe, expect, it, vi } from "vitest"
import { stressStore } from "./state"

describe("stress state", () => {
  it("tells listeners only when something changed, and stops after unsubscribe", () => {
    const seen = vi.fn()
    const off = stressStore.subscribe(seen)
    const s = stressStore.get()
    stressStore.publish({ ...s })
    expect(seen).not.toHaveBeenCalled()
    stressStore.publish({ ...s, level: s.level + 1 })
    expect(seen).toHaveBeenCalledTimes(1)
    off()
    stressStore.publish({ ...s, level: s.level + 2 })
    expect(seen).toHaveBeenCalledTimes(1)
  })
  it("notices a change in the new fields and inside the yard's numbers, and not a copy of them", () => {
    const seen = vi.fn()
    const off = stressStore.subscribe(seen)
    const yard = { chargesLeft: 8, maxCharges: 8, pieces: 10, bodies: 1, joints: 5, debris: "auto" as const, debrisCap: 300, detail: 1, threads: 1, threadsMax: 1, threadSetting: "auto", render: "native" as const }
    stressStore.publish({ ...stressStore.get(), game: "demolition", demo: yard })
    expect(seen).toHaveBeenCalledTimes(1)
    stressStore.publish({ ...stressStore.get(), demo: { ...yard } })
    expect(seen).toHaveBeenCalledTimes(1)
    stressStore.publish({ ...stressStore.get(), demo: { ...yard, chargesLeft: 7 } })
    expect(seen).toHaveBeenCalledTimes(2)
    for (const part of [{ loading: false }, { error: "x" }, { runNote: "Run 10%" }, { running: true }, { game: "city" as const }, { demo: null }]) stressStore.patch(part)
    expect(seen).toHaveBeenCalledTimes(8)
    off()
  })
  it("fills in buttons the game leaves out with ones that do nothing", () => {
    stressStore.controls = { setLevel() {}, setAuto() {} }
    expect(() => { stressStore.controls.detonate(); stressStore.controls.stop(); stressStore.controls.toggleRun() }).not.toThrow()
  })
})
