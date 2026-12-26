import type { Meta, StoryObj } from "@storybook/react-vite"
import { fn } from "storybook/test"
import { FirstScanGuide } from "./FirstScanGuide"

const meta: Meta<typeof FirstScanGuide> = { component: FirstScanGuide, title: "Lathe/FirstScanGuide", args: { onStart: fn(), onOptions: fn() } }
export default meta
type Story = StoryObj<typeof FirstScanGuide>
export const Default: Story = {}

export const FromTheApp: Story = {
  args: {
    plan: [
      { area: "Crashes and restarts", reads: "Blue screens, restarts with no record and graphics driver resets.", admin: "unverified", collectors: ["crash.events"] },
      { area: "Drives", reads: "Each drive's own health report, wear and error counters.", admin: "some", collectors: ["storage"] },
    ],
  },
}
