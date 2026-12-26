import type { Meta, StoryObj } from "@storybook/react-vite"
import { fn } from "storybook/test"
import { sampleBackups, sampleUpgrades } from "@/lib/upgrades"
import { GameUpgradeSection } from "./GameUpgradeSection"

const meta: Meta<typeof GameUpgradeSection> = { component: GameUpgradeSection, title: "Lathe/GameUpgradeSection", args: { upgrade: sampleUpgrades[0], backups: [], onPreview: fn(), onRestore: fn() } }
export default meta
type Story = StoryObj<typeof GameUpgradeSection>

export const WithOffer: Story = {}
export const OnlineGame: Story = { args: { upgrade: sampleUpgrades[2] } }
export const NothingFound: Story = { args: { upgrade: undefined } }
export const WithBackups: Story = { args: { backups: sampleBackups.slice(0, 2) } }
export const Reverted: Story = { args: { backups: sampleBackups.slice(2), onReapply: fn() } }
export const Sample: Story = { args: { sample: true } }
