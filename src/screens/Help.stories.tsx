import type { Meta, StoryObj } from "@storybook/react-vite"
import { HelpScreen } from "./Help"

const meta: Meta<typeof HelpScreen> = { component: HelpScreen, title: "Lathe/Help" }
export default meta
type Story = StoryObj<typeof HelpScreen>
export const Default: Story = {}
