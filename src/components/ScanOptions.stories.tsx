import type { Meta, StoryObj } from "@storybook/react-vite"
import { fn } from "storybook/test"
import { ScanOptions } from "./ScanOptions"

const meta: Meta<typeof ScanOptions> = { component: ScanOptions, title: "PC-Opti/ScanOptions", args: { level: "auto", onLevelChange: fn(), onStart: fn() } }
export default meta
type Story = StoryObj<typeof ScanOptions>

export const Default: Story = {}
export const AutomaticOff: Story = { args: { level: "ask" } }
export const NoClaudeKey: Story = { args: { claudeAvailable: false } }
