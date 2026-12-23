import type { Meta, StoryObj } from "@storybook/react-vite"
import { sampleNetStatus, sampleNetSummary } from "@/lib/netLog"
import { NetworkLog } from "./NetworkLog"

const meta: Meta<typeof NetworkLog> = {
  component: NetworkLog,
  title: "Lathe/NetworkLog",
  args: { status: sampleNetStatus, summary: sampleNetSummary, hours: 6, onHours: () => {}, onEnabled: () => {}, onClear: () => {} },
}
export default meta
type Story = StoryObj<typeof NetworkLog>

export const Default: Story = {}
export const Sample: Story = { args: { sample: true } }
export const OffAndEmpty: Story = { args: { status: { ...sampleNetStatus, enabled: false }, summary: null } }
export const Collecting: Story = { args: { summary: null } }
export const Damaged: Story = { args: { status: { ...sampleNetStatus, enabled: false, problem: "The network log could not be read; it was left as it is" }, summary: null } }
export const NoOutage: Story = { args: { summary: { ...sampleNetSummary, outages: [], notes: [] } } }
