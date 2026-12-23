import type { Meta, StoryObj } from "@storybook/react-vite"
import { ReapplyBanner } from "./ReapplyBanner"

const meta: Meta<typeof ReapplyBanner> = { component: ReapplyBanner, title: "Lathe/ReapplyBanner" }
export default meta
type Story = StoryObj<typeof ReapplyBanner>

const one = { tweakId: "hags", setAt: "2026-12-19T02:10:00Z", now: "Off", wanted: "On", afterWindowsChange: "Windows update KB5034765, 20 Dec" }
const names = { hags: "Hardware GPU scheduling", gamemode: "Game Mode", power: "Power plan", timer: "Timer resolution" }

export const AfterWindowsUpdate: Story = { args: { items: [one], names, onReview: () => {} } }
export const Several: Story = {
  args: { items: [one, { ...one, tweakId: "gamemode", afterWindowsChange: null }, { ...one, tweakId: "power" }, { ...one, tweakId: "timer" }], names, onReview: () => {} },
}
export const Nothing: Story = { args: { items: [], names, onReview: () => {} } }
