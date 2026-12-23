/**
 * Recommended fan-test temperature targets for a given CPU and graphics card.
 *
 * These are written down from published numbers, not looked up live:
 * - AMD lists Tjmax 89 °C for the Ryzen 7000 X3D chips and 95 °C for non-X3D Ryzen 7000/9000 and the 9000 X3D chips.
 *   Ryzen 7000/9000 boost until they reach about 95 °C by design, so a fan target near 85 keeps them quiet without costing speed.
 * - NVIDIA's "maximum GPU temperature" is where the driver starts trimming boost clocks (RTX 5090 90, 5080 and 5070 Ti 88,
 *   5070 85, RTX 40 and 30 series about 90-93). Reviewers call 65-80 °C normal for gaming, so the target sits well under that line.
 */
export interface FanTargets { cpu: number; gpu: number; cpuWhy: string; gpuWhy: string }

const DEFAULT_CPU = 80
const DEFAULT_GPU = 75

function cpuTarget(cpu: string): { value: number; why: string } {
  const m = /ryzen\s+(?:\d\s+)?(\d{4})(x3d|x|g|f)?/i.exec(cpu)
  if (!m) return { value: DEFAULT_CPU, why: "A safe general value for a gaming CPU." }
  const num = Number(m[1])
  const x3d = (m[2] || "").toLowerCase() === "x3d" || /x3d/i.test(cpu)
  const series = Math.floor(num / 1000)
  if (series === 7 && x3d) return { value: 80, why: "Ryzen 7000 X3D chips are rated to 89 °C, so this keeps a 9 °C margin." }
  if (series === 9 && x3d) return { value: 85, why: "Ryzen 9000 X3D chips are rated to 95 °C and keep their full clock speed until they get there; 85 °C keeps the fans calm without costing speed." }
  if (series === 7 || series === 9) return { value: 85, why: "Ryzen 7000/9000 are built to run at up to 95 °C; fans only need to ramp past 85 °C." }
  if (series === 5 && x3d) return { value: 80, why: "The 5800X3D is rated to 90 °C." }
  return { value: DEFAULT_CPU, why: "Typical gaming ceiling for Ryzen 3000/5000." }
}

const NVIDIA_MAX: [RegExp, number][] = [
  [/rtx\s*5090/i, 90], [/rtx\s*5080/i, 88], [/rtx\s*5070\s*ti/i, 88], [/rtx\s*5070/i, 85],
  [/rtx\s*5060\s*ti/i, 87], [/rtx\s*5060/i, 89], [/rtx\s*5050/i, 87],
  [/rtx\s*4\d{3}/i, 90], [/rtx\s*3\d{3}/i, 93], [/rtx\s*2\d{3}/i, 89], [/gtx\s*16\d{2}/i, 92],
]

function gpuTarget(gpu: string): { value: number; why: string } {
  if (!/nvidia|geforce|rtx|gtx/i.test(gpu)) return { value: DEFAULT_GPU, why: "A safe general value for a graphics card." }
  for (const [re, max] of NVIDIA_MAX) {
    if (re.test(gpu)) {
      const value = Math.max(68, Math.min(80, max - 12))
      return { value, why: `NVIDIA starts trimming clock speed at ${max} °C on this card; ${value} °C leaves ${max - value} °C of headroom.` }
    }
  }
  return { value: DEFAULT_GPU, why: "A safe general value for an NVIDIA card." }
}

export function recommendedTargets(cpu: string, gpu: string): FanTargets {
  const c = cpuTarget(cpu), g = gpuTarget(gpu)
  return { cpu: c.value, gpu: g.value, cpuWhy: c.why, gpuWhy: g.why }
}
