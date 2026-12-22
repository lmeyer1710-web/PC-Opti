import type { Meta, StoryObj } from "@storybook/react-vite"
import { fn } from "storybook/test"
import type { BenchmarkRun } from "@/lib/api"
import { steps } from "@/lib/verdict"
import { TweakCheck } from "./TweakCheck"

let n = 0
const run = (avg: number, low: number, tweaks: string[], when: string): BenchmarkRun =>
  ({ id: `s${n++}`, game: "Sample game", label: "x", when, avgFps: avg, low1Fps: low, low01Fps: low, stutters: 0, latencyMs: 0, frameTimes: [], tweaks })

const repeated = [
  run(92.4, 61.8, [], "2026-12-16 18:30"), run(91.7, 61.2, [], "2026-12-16 18:41"),
  run(94.1, 62.1, ["hags"], "2026-12-16 18:52"), run(94.6, 62.5, ["hags"], "2026-12-16 19:03"),
  run(105.2, 74.0, ["hags", "power-plan"], "2026-12-17 20:00"), run(104.4, 73.1, ["hags", "power-plan"], "2026-12-17 20:12"),
]
const once = [run(92.4, 61.8, [], "2026-12-16 18:30"), run(94.1, 66.5, ["hags", "power-plan"], "2026-12-16 18:52")]
const names = { hags: "Hardware GPU scheduling", "power-plan": "High performance power plan" }

const meta = { title: "Components/TweakCheck", component: TweakCheck, args: { names, onRepeat: fn(), onUndo: fn(), sample: true } } satisfies Meta<typeof TweakCheck>
export default meta
type Story = StoryObj<typeof meta>

export const MixedResults: Story = { args: { steps: steps(repeated, "Sample game") } }
export const OneRunEach: Story = { args: { steps: steps(once, "Sample game") } }
