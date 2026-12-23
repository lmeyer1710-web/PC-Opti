import type { Meta, StoryObj } from "@storybook/react-vite"
import { ScanExtras } from "./ScanExtras"

const meta: Meta<typeof ScanExtras> = { component: ScanExtras, title: "Lathe/ScanExtras" }
export default meta
type Story = StoryObj<typeof ScanExtras>

/** In the browser the lists are labelled samples; the three drawers open from their links. */
export const Default: Story = {}
