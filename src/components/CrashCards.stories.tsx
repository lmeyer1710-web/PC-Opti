import type { Meta, StoryObj } from "@storybook/react-vite"
import { sampleCrashes } from "@/lib/crashes"
import { CrashCards } from "./CrashCards"

const meta: Meta<typeof CrashCards> = { component: CrashCards, title: "Lathe/CrashCards", args: { groups: sampleCrashes } }
export default meta
type Story = StoryObj<typeof CrashCards>

export const Default: Story = {}
export const OneCrash: Story = { args: { groups: [{ ...sampleCrashes[0], count: 1, driverResets: 1, last: sampleCrashes[0].first }] } }
export const Sample: Story = { args: { sample: true } }
export const None: Story = { args: { groups: [] } }
