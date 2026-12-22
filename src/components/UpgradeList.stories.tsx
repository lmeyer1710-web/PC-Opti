import type { Meta, StoryObj } from "@storybook/react-vite"
import { fn } from "storybook/test"
import { sampleUpgrades } from "@/lib/upgrades"
import { UpgradeList } from "./UpgradeList"

const meta: Meta<typeof UpgradeList> = { component: UpgradeList, title: "Lathe/UpgradeList", args: { games: sampleUpgrades, onPreview: fn() } }
export default meta
type Story = StoryObj<typeof UpgradeList>

export const Default: Story = {}
export const Empty: Story = { args: { games: [] } }
