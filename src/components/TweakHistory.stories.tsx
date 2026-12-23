import type { Meta, StoryObj } from "@storybook/react-vite"
import { sampleHistory } from "@/lib/tweakHistory"
import { TweakHistory } from "./TweakHistory"

const meta: Meta<typeof TweakHistory> = { component: TweakHistory, title: "Lathe/TweakHistory", args: { changes: sampleHistory, onUndo: () => {} } }
export default meta
type Story = StoryObj<typeof TweakHistory>

export const Default: Story = {}
export const Empty: Story = { args: { changes: [] } }
export const ReadOnly: Story = { args: { onUndo: undefined } }
