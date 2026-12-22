import { Group, Stack, Text, Title } from "@mantine/core"
import { Reveal } from "@/components/Reveal"
import { RowAction } from "@/components/RowAction"
import { when } from "@/lib/format"
import type { ResetTweak } from "@/lib/history"

interface Props {
  items: ResetTweak[]
  names: Record<string, string>
  /** Opens the normal change dialog. Nothing is reapplied silently. */
  onReapply: (tweakId: string) => void
}

/** Settings Lathe changed that Windows (or something else) has since put back. */
export function ResetList({ items, names, onReapply }: Props) {
  return (
    <Stack gap="sm">
      <Title order={2}>Settings Lathe changed that no longer hold</Title>
      {!items.length && <Text size="sm" c="dimmed">All the settings Lathe changed are still as it set them.</Text>}
      {items.map((r, i) => (
        <Reveal key={r.tweakId} index={i}>
          <Group justify="space-between" wrap="nowrap" align="flex-start" py="xs">
            <Stack gap={0}>
              <Text size="sm" fw={600}>{names[r.tweakId] ?? r.tweakId}</Text>
              <Text size="sm" c="dimmed">Set to {r.wanted} on {when(r.setAt)}. It is {r.now} now.</Text>
              {r.afterWindowsChange && <Text size="sm" c="dimmed">Windows changed after you set it: {r.afterWindowsChange}.</Text>}
            </Stack>
            <RowAction onClick={() => onReapply(r.tweakId)}>Reapply</RowAction>
          </Group>
        </Reveal>
      ))}
    </Stack>
  )
}
