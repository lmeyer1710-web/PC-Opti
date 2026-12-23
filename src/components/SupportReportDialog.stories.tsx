import type { Meta, StoryObj } from "@storybook/react-vite"
import { fn } from "storybook/test"
import { SupportReportDialog } from "./SupportReportDialog"

const meta: Meta<typeof SupportReportDialog> = {
  component: SupportReportDialog,
  title: "Lathe/SupportReportDialog",
  args: { opened: true, text: "SAMPLE REPORT, not from this PC\nRefresh rate: Display 1 runs at 60 Hz but supports 165 Hz.", onClose: fn(), onCopy: fn(), onSave: fn() },
}
export default meta
type Story = StoryObj<typeof SupportReportDialog>

export const Default: Story = {}
