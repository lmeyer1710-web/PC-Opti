import type { Meta, StoryObj } from "@storybook/react-vite"
import { RowAction } from "./RowAction"

const meta: Meta<typeof RowAction> = { component: RowAction, title: "Lathe/RowAction" }
export default meta
type Story = StoryObj<typeof RowAction>

export const Default: Story = { args: { children: "Revert" } }
export const Destructive: Story = { args: { children: "Restore", destructive: true } }
