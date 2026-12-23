import type { Meta, StoryObj } from "@storybook/react-vite"
import { ConflictNotice } from "./ConflictNotice"

const meta: Meta<typeof ConflictNotice> = { component: ConflictNotice, title: "Lathe/ConflictNotice" }
export default meta
type Story = StoryObj<typeof ConflictNotice>

export const Fans: Story = {
  args: { action: "fans", warning: "iCUE is running and may also control fans or lights. Two programs setting the same fans can fight each other. Lathe leaves them running; close one if the fans misbehave." },
}
export const ModManager: Story = {
  args: { action: "gameFiles", warning: "Vortex is running. Close it before Lathe changes files in a game folder, so the two do not disagree about what is installed. Lathe never touches mod folders." },
}
export const Nothing: Story = { args: { action: "fans", warning: null } }
export const Browser: Story = { args: { action: "fans" } }
