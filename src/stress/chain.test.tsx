import { describe, expect, it } from "vitest"
import { CHAIN_RADIUS, caught } from "./chain"

const at = (x: number, y = 0, z = 0) => ({ x, y, z })

describe("chain reactions", () => {
  it("a blast sets off charges close enough to it", () => {
    const hit = caught(at(0), [at(1), at(CHAIN_RADIUS - 0.1), at(CHAIN_RADIUS + 1), at(30)])
    expect(hit).toEqual([0, 1])
  })
  it("measures in three dimensions", () => {
    expect(caught(at(0), [at(0, CHAIN_RADIUS + 0.5, 0)])).toEqual([])
  })
  it("nothing around, nothing caught", () => {
    expect(caught(at(0), [])).toEqual([])
  })
})
