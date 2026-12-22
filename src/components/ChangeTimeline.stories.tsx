import type { Meta, StoryObj } from "@storybook/react-vite"
import { sampleTimeline } from "@/lib/history"
import { ChangeTimeline } from "./ChangeTimeline"

const meta: Meta<typeof ChangeTimeline> = { component: ChangeTimeline, title: "Lathe/ChangeTimeline", args: { events: sampleTimeline, names: { hags: "Hardware-accelerated GPU scheduling" } } }
export default meta
type Story = StoryObj<typeof ChangeTimeline>

export const Default: Story = {}
export const Empty: Story = { args: { events: [] } }
