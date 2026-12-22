import type { Meta, StoryObj } from "@storybook/react-vite"
import { fn } from "storybook/test"
import { sampleUpgrades } from "@/lib/upgrades"
import { UpgradePreview } from "./UpgradePreview"

const meta: Meta<typeof UpgradePreview> = { component: UpgradePreview, title: "Lathe/UpgradePreview", args: { game: sampleUpgrades[0], onClose: fn(), onApply: fn(async () => {}) } }
export default meta
type Story = StoryObj<typeof UpgradePreview>

export const Default: Story = {}
export const GameRunning: Story = { args: { game: { ...sampleUpgrades[0], running: true } } }
