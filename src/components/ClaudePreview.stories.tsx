import type { Meta, StoryObj } from "@storybook/react-vite"
import { fn } from "storybook/test"
import { sampleReport } from "@/lib/scan"
import { ClaudePreview } from "./ClaudePreview"
import { StepsDialog } from "./StepsDialog"

const text = sampleReport({ symptoms: [], since: "", note: "", deep: false, ai: true, level: "auto" }).sentText
const meta: Meta<typeof ClaudePreview> = { component: ClaudePreview, title: "PC-Opti/ClaudePreview", args: { opened: true, text, onSend: fn(), onSkip: fn() } }
export default meta

export const ExactText: StoryObj<typeof ClaudePreview> = {}
export const ManualSteps: StoryObj = {
  render: () => <StepsDialog onClose={fn()} opinion={sampleReport({ symptoms: [], since: "", note: "", deep: false, ai: true, level: "auto" }).opinions[0]} />,
}
