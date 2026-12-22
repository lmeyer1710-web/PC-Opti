import type { Meta, StoryObj } from "@storybook/react-vite"
import { fn } from "storybook/test"
import { sampleReset } from "@/lib/history"
import { ResetList } from "./ResetList"

const meta: Meta<typeof ResetList> = { component: ResetList, title: "Lathe/ResetList", args: { items: sampleReset, names: { hags: "Hardware-accelerated GPU scheduling" }, onReapply: fn() } }
export default meta
type Story = StoryObj<typeof ResetList>

export const Default: Story = {}
export const AllHold: Story = { args: { items: [] } }
