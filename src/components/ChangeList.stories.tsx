import type { Meta, StoryObj } from "@storybook/react-vite"
import { ChangeList } from "./ChangeList"

const meta: Meta<typeof ChangeList> = { component: ChangeList, title: "PC-Opti/ChangeList" }
export default meta
type Story = StoryObj<typeof ChangeList>

export const Mixed: Story = {
  args: {
    changes: [
      { kind: "registry", target: "HKLM\\SYSTEM\\CurrentControlSet\\Control\\Power\\PowerThrottling\\PowerThrottlingOff", from: "(not set)", to: "1" },
      { kind: "nvidia", target: "Base profile > Low Latency Mode", from: "Off", to: "On" },
      { kind: "service", target: "SysMain", from: "Automatic", to: "Manual" },
    ],
  },
}
