import { describe, expect, it } from "vitest"
import { recommendedTargets } from "./fanTargets"

describe("recommendedTargets", () => {
  it("keeps a margin under the 89 C limit of Ryzen 7000 X3D", () => {
    expect(recommendedTargets("AMD Ryzen 7 7800X3D 8-Core Processor", "").cpu).toBe(80)
  })
  it("lets Ryzen 9000 chips, including X3D, run warm by design", () => {
    expect(recommendedTargets("AMD Ryzen 7 9800X3D 8-Core Processor", "").cpu).toBe(85)
    expect(recommendedTargets("AMD Ryzen 9 9950X 16-Core Processor", "").cpu).toBe(85)
  })
  it("uses the card's published limit", () => {
    expect(recommendedTargets("", "NVIDIA GeForce RTX 5080").gpu).toBe(76)
    expect(recommendedTargets("", "NVIDIA GeForce RTX 5070 Ti").gpu).toBe(76)
    expect(recommendedTargets("", "NVIDIA GeForce RTX 5070").gpu).toBe(73)
    expect(recommendedTargets("", "NVIDIA GeForce RTX 4070 SUPER").gpu).toBe(78)
  })
  it("falls back to safe defaults for anything it does not know", () => {
    const t = recommendedTargets("Mystery CPU", "Mystery GPU")
    expect([t.cpu, t.gpu]).toEqual([80, 75])
  })
})
