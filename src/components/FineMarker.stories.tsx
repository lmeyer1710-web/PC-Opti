import type { Meta, StoryObj } from "@storybook/react-vite"
import { fn } from "storybook/test"
import { sampleScans, sampleSinceFine } from "@/lib/history"
import { FineMarker } from "./FineMarker"

const meta: Meta<typeof FineMarker> = { component: FineMarker, title: "Lathe/FineMarker", args: { scans: sampleScans.map((s) => ({ ...s, fine: false })), since: null, onMark: fn(), onClear: fn() } }
export default meta
type Story = StoryObj<typeof FineMarker>

export const NothingMarked: Story = {}
export const Marked: Story = { args: { scans: sampleScans, since: sampleSinceFine } }
export const NothingChanged: Story = { args: { scans: sampleScans, since: { since: sampleScans[0].takenAt, changes: [] } } }
export const NoScansYet: Story = { args: { scans: [] } }
