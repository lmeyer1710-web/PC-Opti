import type { Meta, StoryObj } from "@storybook/react-vite"
import { StateNote } from "@/components/StateNote"

const meta: Meta<typeof StateNote> = { title: "Components/StateNote", component: StateNote }
export default meta
type Story = StoryObj<typeof StateNote>

export const Loading: Story = { args: { kind: "loading" } }
export const Empty: Story = { args: { kind: "empty", children: "No scans yet. Run a health check first." } }
export const ReadFailed: Story = { args: { kind: "error", children: "Not available: Lathe could not read its own details." } }
export const NotMeasured: Story = { args: { kind: "availability", value: { state: "notMeasured", because: "the graphics driver did not report memory" } } }
export const NotAvailable: Story = { args: { kind: "availability", value: { state: "notAvailable", because: "this edition of Windows does not have it" } } }
export const NeedsAdmin: Story = { args: { kind: "availability", value: { state: "needsAdmin" } } }
