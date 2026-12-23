import type { Meta, StoryObj } from "@storybook/react-vite"
import { PendingRestartNotice } from "./PendingRestartNotice"

const meta: Meta<typeof PendingRestartNotice> = { component: PendingRestartNotice, title: "Lathe/PendingRestartNotice" }
export default meta
type Story = StoryObj<typeof PendingRestartNotice>

export const Waiting: Story = {
  args: { restart: { pending: true, reasons: ["Windows Update is waiting for a restart.", "A file is queued to be replaced at the next start."], notice: "Windows is waiting for a restart. Restart first for a fair result." } },
}
export const Unknown: Story = { args: { restart: { pending: null, reasons: [], notice: "Lathe could not tell whether Windows is waiting for a restart." } } }
export const NotWaiting: Story = { args: { restart: { pending: false, reasons: [], notice: null } } }
