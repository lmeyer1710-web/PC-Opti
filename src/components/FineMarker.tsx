import { StateNote } from "@/components/StateNote"
import { useState } from "react"
import { Button, Group, Select, Stack, Text, Title } from "@mantine/core"
import { ChangeTimeline } from "@/components/ChangeTimeline"
import { when } from "@/lib/format"
import type { ScanPoint, SinceFine } from "@/lib/history"

interface Props {
  scans: ScanPoint[]
  since: SinceFine | null
  names?: Record<string, string>
  onMark: (takenAt: string) => void
  onClear: () => void
}

/** Pick the scan from when the PC was fine, then see what is different since. */
export function FineMarker({ scans, since, names, onMark, onClear }: Props) {
  const [pick, setPick] = useState<string | null>(null)
  const fine = scans.find((s) => s.fine)
  return (
    <Stack gap="sm">
      <Title order={2}>Since it was fine</Title>
      {!scans.length ? (
        <StateNote kind="empty">No scans yet. Run a health check, then come back and mark the one from when everything worked.</StateNote>
      ) : fine ? (
        <Group justify="space-between">
          <Text size="sm">Marked as fine: {when(fine.takenAt)}</Text>
          <Button variant="default" size="xs" onClick={onClear}>Clear</Button>
        </Group>
      ) : (
        <Group>
          <Select
            aria-label="Scan from when the PC was fine"
            placeholder="Pick a past scan"
            w={240}
            data={scans.map((s) => ({ value: s.takenAt, label: when(s.takenAt) }))}
            value={pick}
            onChange={setPick}
          />
          <Button variant="default" disabled={!pick} onClick={() => pick && onMark(pick)}>This was fine</Button>
        </Group>
      )}
      {fine && since && (since.changes.length
        ? <ChangeTimeline events={since.changes} names={names} />
        : <Text size="sm" c="dimmed">Nothing has changed since then.</Text>)}
    </Stack>
  )
}
