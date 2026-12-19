import type { ReactNode } from "react"
import { Group, Stack, Text, Title } from "@mantine/core"

/** Screen title, one optional line of context, and the screen's actions on the right. */
export function PageHeader({ title, context, actions }: { title: string; context?: ReactNode; actions?: ReactNode }) {
  return (
    <Group justify="space-between" align="flex-end" wrap="nowrap">
      <Stack gap={2}>
        <Title order={1}>{title}</Title>
        {context && <Text c="dimmed" size="sm">{context}</Text>}
      </Stack>
      {actions && <Group gap="sm" wrap="nowrap">{actions}</Group>}
    </Group>
  )
}
