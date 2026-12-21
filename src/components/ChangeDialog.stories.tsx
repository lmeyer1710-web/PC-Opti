import type { Meta, StoryObj } from "@storybook/react-vite"
import { fn } from "storybook/test"
import { ChangeDialog } from "./ChangeDialog"

const meta: Meta<typeof ChangeDialog> = {
  component: ChangeDialog,
  title: "PC-Opti/ChangeDialog",
  args: { opened: true, onClose: fn(), onConfirm: fn(async () => {}) },
}
export default meta
type Story = StoryObj<typeof ChangeDialog>

export const RegistryChange: Story = {
  args: {
    title: "Apply 1 optimization",
    description: "Each change is logged and can be reverted from Restore & log.",
    confirmLabel: "Apply 1",
    changes: [{ kind: "registry", target: "HKLM\\SYSTEM\\CurrentControlSet\\Control\\GraphicsDrivers\\HwSchMode", from: "1", to: "2" }],
  },
}
export const Restart: Story = {
  args: { title: "Resizable BAR is set in the BIOS", description: "PC-Opti can restart straight into BIOS setup.", confirmLabel: "Restart into BIOS", changes: [], restorePointOption: false },
}
