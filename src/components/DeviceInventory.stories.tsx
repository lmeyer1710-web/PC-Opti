import type { Meta, StoryObj } from "@storybook/react-vite"
import { sampleInventory } from "@/lib/deviceInventory"
import { DeviceInventory } from "./DeviceInventory"

const meta: Meta<typeof DeviceInventory> = { component: DeviceInventory, title: "Lathe/DeviceInventory", args: { inventory: sampleInventory } }
export default meta
type Story = StoryObj<typeof DeviceInventory>

export const Default: Story = {}
export const Sample: Story = { args: { sample: true } }
export const NothingRead: Story = { args: { inventory: { checked: false, groups: [] } } }
export const NoneFound: Story = { args: { inventory: { checked: true, groups: [{ key: "audio", label: "Audio", checked: true, names: [] }] } } }
