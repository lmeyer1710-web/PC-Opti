import type { Meta, StoryObj } from "@storybook/react-vite"
import { fn } from "storybook/test"
import { TweakHistory } from "./TweakHistory"

const value = (undoRecord: string, target: string, from: string, to: string, undone = false) => ({ undoRecord, target, from, to, undone })
const meta: Meta<typeof TweakHistory> = {
  component: TweakHistory,
  title: "Lathe/TweakHistory",
  args: {
    names: { hags: "Hardware-accelerated GPU scheduling" },
    onRevert: fn(),
    items: [
      { tweakId: "hags", time: "2026-12-18 02:10:51", kind: "registry", undone: "none", values: [value("a", "HKLM\\SYSTEM\\CurrentControlSet\\Control\\GraphicsDrivers\\HwSchMode", "1", "2")] },
      { tweakId: "game-dvr", time: "2026-12-18 02:10:50", kind: "registry", undone: "some", values: [value("b", "HKCU\\System\\GameConfigStore\\GameDVR_Enabled", "1", "0"), value("c", "HKCU\\System\\GameConfigStore\\GameDVR_FSEBehavior", "0", "2", true)] },
    ],
  },
}
export default meta
type Story = StoryObj<typeof TweakHistory>

export const Default: Story = {}
export const Nothing: Story = { args: { items: [] } }
