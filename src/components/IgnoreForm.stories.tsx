import type { Meta, StoryObj } from "@storybook/react-vite"
import { fn } from "storybook/test"
import { IgnoreForm } from "./IgnoreForm"

const meta: Meta<typeof IgnoreForm> = { component: IgnoreForm, title: "Lathe/IgnoreForm", args: { title: "Wi-Fi drops after a driver change", onIgnore: fn(async () => {}) } }
export default meta
type Story = StoryObj<typeof IgnoreForm>

export const Closed: Story = {}
