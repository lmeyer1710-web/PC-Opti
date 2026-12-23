import type { Meta, StoryObj } from "@storybook/react-vite"
import { CollectorCheck, type SelfTest } from "./CollectorCheck"

const sample: SelfTest = {
  steps: [
    { id: "system", result: "worked", state: "ok", ms: 120, factsExpected: 4, factsRead: 4, note: null },
    { id: "events", result: "not measured", state: "timeout", ms: 9000, factsExpected: 10, factsRead: 2, note: "Took too long" },
  ],
  totalMs: 9120, worked: 1, notMeasured: 1, errors: 0, text: "Collector check (sample)",
}
const meta: Meta<typeof CollectorCheck> = { component: CollectorCheck, title: "Lathe/CollectorCheck", args: { run: async () => sample } }
export default meta
type Story = StoryObj<typeof CollectorCheck>
export const Idle: Story = {}
