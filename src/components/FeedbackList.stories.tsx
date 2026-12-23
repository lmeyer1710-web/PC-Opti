import type { Meta, StoryObj } from "@storybook/react-vite"
import { FeedbackList } from "./FeedbackList"

const meta: Meta<typeof FeedbackList> = {
  component: FeedbackList,
  title: "Lathe/FeedbackList",
  args: {
    entries: [{ rule: "crash.no-evidence", severity: "warn", at: "2026-12-23 04:00:00", reason: "Turned off on purpose", evidence: [] }],
    onRemove: async () => {},
    getText: async () => "{\n  \"entries\": 1\n}",
  },
}
export default meta
type Story = StoryObj<typeof FeedbackList>
export const One: Story = {}
