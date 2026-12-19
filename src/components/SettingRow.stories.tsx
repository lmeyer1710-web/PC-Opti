import type { Meta, StoryObj } from "@storybook/react-vite"
import { Switch } from "@mantine/core"
import { SettingRow } from "./SettingRow"

const meta: Meta<typeof SettingRow> = { component: SettingRow, title: "PC-Opti/SettingRow" }
export default meta
type Story = StoryObj<typeof SettingRow>

export const WithHint: Story = { args: { label: "Game watcher", hint: "Applies a game's profile when it starts", labelFor: "w", children: <Switch id="w" defaultChecked /> } }
export const Plain: Story = { args: { label: "Restore point before changes", labelFor: "r", children: <Switch id="r" defaultChecked /> } }
