import type { Meta, StoryObj } from "@storybook/react-vite"
import { Group } from "@mantine/core"
import { RiskBadge, SeverityBadge } from "./Severity"

const meta: Meta = { title: "PC-Opti/Severity" }
export default meta

export const Severities: StoryObj = { render: () => <Group><SeverityBadge severity="problem" /><SeverityBadge severity="warn" /><SeverityBadge severity="info" /><SeverityBadge severity="ok" /></Group> }
export const Risks: StoryObj = { render: () => <Group><RiskBadge risk="low" /><RiskBadge risk="medium" /><RiskBadge risk="high" /></Group> }
