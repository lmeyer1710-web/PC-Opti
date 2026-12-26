import type { Meta, StoryObj } from "@storybook/react-vite"
import { fn } from "storybook/test"
import { sampleBackups } from "@/lib/upgrades"
import { BackupList } from "./BackupList"

const meta: Meta<typeof BackupList> = { component: BackupList, title: "Lathe/BackupList", args: { backups: sampleBackups, onRestore: fn(), onReapply: fn() } }
export default meta
type Story = StoryObj<typeof BackupList>

export const Default: Story = {}
export const Empty: Story = { args: { backups: [] } }
