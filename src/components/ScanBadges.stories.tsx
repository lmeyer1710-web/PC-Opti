import type { Meta, StoryObj } from "@storybook/react-vite"
import { Group } from "@mantine/core"
import { FindingBadge, OpinionBadge, VerdictBadge } from "./ScanBadges"

const meta: Meta = { title: "PC-Opti/ScanBadges" }
export default meta

export const Findings: StoryObj = { render: () => (
  <Group>
    <FindingBadge finding={{ state: "open", severity: "problem" }} />
    <FindingBadge finding={{ state: "open", severity: "warn" }} />
    <FindingBadge finding={{ state: "fixed-auto", severity: "warn" }} />
    <FindingBadge finding={{ state: "fixed", severity: "warn" }} />
    <FindingBadge finding={{ state: "put-back", severity: "warn" }} />
    <FindingBadge finding={{ state: "waiting", severity: "warn" }} />
  </Group>
) }
export const Opinions: StoryObj = { render: () => <Group><OpinionBadge confidence="likely" /><OpinionBadge confidence="possible" /></Group> }
export const Verdicts: StoryObj = { render: () => <Group><VerdictBadge verdict="fixed" /><VerdictBadge verdict="nochange" /><VerdictBadge verdict="early" /></Group> }
