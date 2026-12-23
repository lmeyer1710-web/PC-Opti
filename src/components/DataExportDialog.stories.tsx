import type { Meta, StoryObj } from "@storybook/react-vite"
import { fn } from "storybook/test"
import { DataExportDialog } from "./DataExportDialog"

const meta: Meta<typeof DataExportDialog> = {
  component: DataExportDialog,
  title: "Lathe/DataExportDialog",
  args: { opened: true, onClose: fn(), getText: async (f) => (f === "json" ? "{\n  \"scans\": []\n}" : "date,finding\n"), onSave: async (_f, p) => p },
}
export default meta
type Story = StoryObj<typeof DataExportDialog>
export const Open: Story = {}
