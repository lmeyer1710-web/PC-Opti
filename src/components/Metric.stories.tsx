import type { Meta, StoryObj } from "@storybook/react-vite"
import { Metric } from "./Metric"

const meta: Meta<typeof Metric> = { component: Metric, title: "PC-Opti/Metric" }
export default meta
type Story = StoryObj<typeof Metric>

export const Temperature: Story = { args: { value: 61.4, decimals: 0, unit: "°C", label: "CPU temperature" } }
export const Score: Story = { args: { value: 78, label: "System score out of 100", size: "xl", color: "cyan" } }
export const BetterThanBaseline: Story = { args: { value: 72.9, decimals: 1, label: "1% low FPS", diff: 18 } }
export const FewerStutters: Story = { args: { value: 6, label: "Stutters", diff: -73.9, lowerIsBetter: true } }
