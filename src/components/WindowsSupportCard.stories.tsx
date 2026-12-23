import type { Meta, StoryObj } from "@storybook/react-vite"
import { WindowsSupportCard } from "./WindowsSupportCard"

const meta: Meta<typeof WindowsSupportCard> = { component: WindowsSupportCard, title: "Lathe/WindowsSupportCard" }
export default meta
type Story = StoryObj<typeof WindowsSupportCard>

const source = { sourceTitle: "Microsoft Lifecycle: Windows 10 Home and Pro", sourceUrl: "https://learn.microsoft.com/en-us/lifecycle/products/windows-10-home-and-pro", checkedOn: "2026-12-22", expires: "2027-06-22" }

export const Ended: Story = {
  args: { card: { state: "ended", product: "Windows 10 Home and Pro, version 22H2", ends: "2025-10-14", text: "Microsoft's lifecycle page lists support for Windows 10 Home and Pro, version 22H2 as ended on 2025-10-14. Windows keeps working. Lathe has not checked whether any extended update program applies to this PC; Microsoft's lifecycle page says what is offered.", ...source } },
}
export const Supported: Story = { args: { card: { state: "supported", product: "Windows 10 Home and Pro, version 22H2", ends: "2025-10-14", text: "Microsoft's lifecycle page lists support for Windows 10 Home and Pro, version 22H2 until 2025-10-14.", ...source } } }
export const Unknown: Story = {
  args: { card: { state: "unknown", product: null, ends: null, text: "Lathe does not have the support date for this version or edition of Windows 10. Microsoft's lifecycle pages list the support dates for your version of Windows.", sourceTitle: null, sourceUrl: "https://learn.microsoft.com/en-us/lifecycle/products/windows-10-home-and-pro", checkedOn: null, expires: null } },
}
