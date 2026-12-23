// When a load test must stop by itself. The test pushes the graphics card hard on purpose, so it watches for the card asking
// to be let off. A software power cap is normal at full load and is not a reason to stop; the hardware reasons are.

/** Bits of NVML's "clocks event reasons" word. */
export const THROTTLE_BITS = { swPowerCap: 0x4, hwSlowdown: 0x8, hwThermal: 0x40, hwPowerBrake: 0x80 } as const

/** Hard limits in degrees C, used when the card reports no reason. Deliberately below where cards protect themselves. */
export const GPU_STOP_C = 91
export const CPU_STOP_C = 99

export interface SafetySample {
  /** NVML clock event reasons, or null when this PC can't report them (anything but an NVIDIA card with its driver). */
  throttle: number | null
  gpuTemp: number | null
  cpuTemp?: number | null
}

/** Plain words for why the test should stop now, or null to carry on. */
export function stopReason(s: SafetySample): string | null {
  const t = s.throttle ?? 0
  if (t & THROTTLE_BITS.hwThermal) return "The graphics card says it is too hot and is slowing itself down."
  if (t & THROTTLE_BITS.hwPowerBrake) return "The graphics card's power brake engaged: it is being cut back for power."
  if (t & THROTTLE_BITS.hwSlowdown) return "The graphics card is slowing itself down to protect itself."
  if (s.gpuTemp !== null && s.gpuTemp > GPU_STOP_C) return `The graphics card reached ${Math.round(s.gpuTemp)} °C, above this test's limit of ${GPU_STOP_C} °C.`
  if (s.cpuTemp != null && s.cpuTemp > CPU_STOP_C) return `The processor reached ${Math.round(s.cpuTemp)} °C, above this test's limit of ${CPU_STOP_C} °C.`
  return null
}
