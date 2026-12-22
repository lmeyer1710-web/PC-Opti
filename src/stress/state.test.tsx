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
})
