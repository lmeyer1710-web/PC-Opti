import type { Meta, StoryObj } from "@storybook/react-vite"
import { fn } from "storybook/test"
import { IgnoredList } from "./IgnoredList"

const meta: Meta<typeof IgnoredList> = { component: IgnoredList, title: "Lathe/IgnoredList", args: { onUnignore: fn() } }
export default meta
type Story = StoryObj<typeof IgnoredList>

const one = { id: "wifi.driver-drops", title: "Wi-Fi drops after a driver change", reason: "Router is being replaced", ignoredOn: "2026-12-22", revisitOn: "2027-02-01" }
export const Listed: Story = { args: { ignored: [one] } }
export const BackAgain: Story = { args: { ignored: [one], reappeared: [{ id: "wifi.driver-drops", ignoredOn: "2026-12-22", why: "Wi-Fi drops are back and worse than when you ignored them." }] } }
