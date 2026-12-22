import type { Meta, StoryObj } from "@storybook/react-vite"
import { NeedsLook } from "./NeedsLook"

const meta: Meta<typeof NeedsLook> = { component: NeedsLook, title: "Lathe/NeedsLook", args: { onOpen: () => {}, onAll: () => {} } }
export default meta
type Story = StoryObj<typeof NeedsLook>

const row = (id: string, level: "problem" | "warn", text: string) => ({ id, level, text, action: "View", screen: "health" as const, focus: id })

export const Mixed: Story = { args: { items: [row("bsod", "problem", "3 blue screens in 30 days"), row("update", "warn", "Update 0.9.0 is ready"), row("refresh", "warn", "Refresh rate")] } }
export const MoreThanFit: Story = { args: { items: ["a", "b", "c", "d", "e", "f"].map((x) => row(x, "warn", `Finding ${x}`)) } }
export const NothingNeedsYou: Story = { args: { items: [] } }
export const NotCheckedYet: Story = { args: { items: [], unchecked: true } }
