import { Group, Stack, Text, Title } from "@mantine/core"
import { shortTarget } from "@/components/ChangeList"
import { Reveal } from "@/components/Reveal"
import { RowAction } from "@/components/RowAction"
import { when } from "@/lib/format"
import type { TweakChange } from "@/lib/api"

interface Props {
  items: TweakChange[]
  /** Tweak id to the name the person knows it by. An id with no name shows as it is. */
  names: Record<string, string>
  /** Puts one value back, by its undo record. */
  onRevert: (undoRecord: string) => void
}

const status = { none: "", some: "Partly undone", all: "Undone" } as const

/** What Lathe changed, one row per action, with each value it wrote and a way to put each one back. */
export function TweakHistory({ items, names, onRevert }: Props) {
  return (
    <Stack gap="sm">
      <Title order={2}>What each change did</Title>
      {!items.length && <Text size="sm" c="dimmed">Lathe has not changed anything on this PC yet.</Text>}
      {items.map((c, i) => (
        <Reveal key={`${c.tweakId}-${c.time}`} index={i}>
          <Stack gap={4} py="xs" opacity={c.undone === "all" ? 0.55 : 1}>
            <Group justify="space-between" wrap="nowrap">
              <Text size="sm" fw={600}>{names[c.tweakId] ?? c.tweakId}</Text>
              <Text size="sm" c="dimmed">{[when(c.time), status[c.undone]].filter(Boolean).join(" · ")}</Text>
            </Group>
            {c.values.map((v) => (
              <Group key={v.undoRecord} justify="space-between" wrap="nowrap" pl="md">
                <Text size="sm" truncate="end" title={v.target}>
                  {shortTarget(v.target)}: <Text span c="dimmed">{v.from}</Text> → {v.to}
                </Text>
                {v.undone ? <Text size="sm" c="dimmed">Undone</Text> : <RowAction onClick={() => onRevert(v.undoRecord)}>Revert</RowAction>}
              </Group>
            ))}
          </Stack>
        </Reveal>
      ))}
    </Stack>
  )
}
