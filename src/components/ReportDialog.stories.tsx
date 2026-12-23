import type { Meta, StoryObj } from "@storybook/react-vite"
import { fn } from "storybook/test"
import { ReportDialog } from "./ReportDialog"

const meta: Meta<typeof ReportDialog> = {
  component: ReportDialog,
  title: "Lathe/ReportDialog",
  args: { opened: true, onClose: fn(), getText: async (f) => (f === "md" ? "# Lathe scan report\n\nSample text, no names or addresses." : "<h1>Lathe scan report</h1>"), onSave: async () => "Downloads\\Lathe-scan-report.md" },
}
export default meta
type Story = StoryObj<typeof ReportDialog>

export const Open: Story = {}
