import type { ReactNode } from "react"
import { Group, Stack, Text } from "@mantine/core"

/** One setting: name and an optional short hint on the left, its control on the right. */
export function SettingRow({ label, hint, labelFor, children }: { label: string; hint?: string; labelFor?: string; children: ReactNode }) {
  return (
    <Group justify="space-between" wrap="nowrap" py="sm" gap="xl">
      <Stack gap={2}>
        <Text component="label" htmlFor={labelFor} size="sm" fw={500}>{label}</Text>
        {hint && <Text size="xs" c="dimmed">{hint}</Text>}
      </Stack>
      {children}
    </Group>
  )
}
