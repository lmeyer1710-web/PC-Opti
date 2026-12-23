import type { Meta, StoryObj } from "@storybook/react-vite"
import { fn } from "storybook/test"
import { sampleStartup } from "@/lib/startup"
import { StartupTable } from "./StartupTable"

const meta: Meta<typeof StartupTable> = { component: StartupTable, title: "Lathe/StartupTable", args: { list: sampleStartup, onToggle: fn() } }
export default meta
type Story = StoryObj<typeof StartupTable>

export const Default: Story = {}
export const Empty: Story = { args: { list: { items: [], running: 0, switchedOff: 0 } } }
