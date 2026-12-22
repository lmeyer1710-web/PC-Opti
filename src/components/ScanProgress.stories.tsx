import type { Meta, StoryObj } from "@storybook/react-vite"
import { fn } from "storybook/test"
import { ScanProgress } from "./ScanProgress"

const steps = ["Settings, drivers and devices", "Wi-Fi history", "Crashes and restarts", "Rules and what changed", "Claude", "Safe fixes"]
const meta: Meta<typeof ScanProgress> = { component: ScanProgress, title: "PC-Opti/ScanProgress", args: { steps, current: 2, onCancel: fn() } }
export default meta
type Story = StoryObj<typeof ScanProgress>

export const Midway: Story = {}
export const WaitingForYou: Story = { args: { current: 4, waiting: "Claude" } }
