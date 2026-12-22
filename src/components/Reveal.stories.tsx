import type { Meta, StoryObj } from "@storybook/react-vite"
import { Text } from "@mantine/core"
import { Reveal } from "./Reveal"

const meta: Meta<typeof Reveal> = { component: Reveal, title: "Lathe/Reveal" }
export default meta
type Story = StoryObj<typeof Reveal>

export const Default: Story = { args: { children: <Text>Content that fades in</Text> } }
export const Staggered: Story = { args: { index: 4, children: <Text>The fifth item in a list</Text> } }
