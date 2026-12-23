import { describe, expect, it } from "vitest"
import { THROTTLE_BITS, stopReason } from "./safety"

describe("stopReason", () => {
  it("lets the run go on when nothing is wrong", () => {
    expect(stopReason({ throttle: 0, gpuTemp: 70 })).toBeNull()
    expect(stopReason({ throttle: null, gpuTemp: null })).toBeNull()
  })

  it("stops on hardware slowdown, hardware thermal slowdown and the power brake", () => {
    expect(stopReason({ throttle: THROTTLE_BITS.hwSlowdown, gpuTemp: 60 })).toMatch(/slow(ing)? itself down/i)
    expect(stopReason({ throttle: THROTTLE_BITS.hwThermal, gpuTemp: 60 })).toMatch(/too hot/i)
    expect(stopReason({ throttle: THROTTLE_BITS.hwPowerBrake, gpuTemp: 60 })).toMatch(/power/i)
  })

  it("does not stop for a software power cap alone: that is a card using its power budget", () => {
    expect(stopReason({ throttle: 0x4, gpuTemp: 60 })).toBeNull()
    expect(stopReason({ throttle: 0x1 | 0x4, gpuTemp: 60 })).toBeNull()
  })

  it("stops at a hard temperature limit even when no reason is reported", () => {
    expect(stopReason({ throttle: null, gpuTemp: 92 })).toMatch(/92/)
    expect(stopReason({ throttle: 0, gpuTemp: 91 })).toBeNull()
  })

  it("stops if the temperature of the processor is over its limit too", () => {
    expect(stopReason({ throttle: null, gpuTemp: null, cpuTemp: 100 })).toMatch(/processor/i)
  })
})
