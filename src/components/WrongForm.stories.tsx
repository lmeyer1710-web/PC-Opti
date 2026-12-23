import type { Meta, StoryObj } from "@storybook/react-vite"
import { WrongForm } from "./WrongForm"

const meta: Meta<typeof WrongForm> = { component: WrongForm, title: "Lathe/WrongForm", args: { title: "Crash recording is off", onReport: async () => {} } }
export default meta
type Story = StoryObj<typeof WrongForm>
export const Closed: Story = {}
