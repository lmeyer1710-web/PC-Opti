import type { Meta, StoryObj } from "@storybook/react-vite"
import { fn } from "storybook/test"
import { FirstScanGuide } from "./FirstScanGuide"

const meta: Meta<typeof FirstScanGuide> = { component: FirstScanGuide, title: "Lathe/FirstScanGuide", args: { onStart: fn(), onOptions: fn() } }
export default meta
type Story = StoryObj<typeof FirstScanGuide>
export const Default: Story = {}
