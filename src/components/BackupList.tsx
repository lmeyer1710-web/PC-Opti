import { Group, Stack, Text } from "@mantine/core"
import { Reveal } from "@/components/Reveal"
import { RowAction } from "@/components/RowAction"
import { when } from "@/lib/format"
import { revertedText, type UpgradeBackup } from "@/lib/upgrades"

interface Props { backups: UpgradeBackup[]; onRestore: (id: string) => void; /** Opens the preview again for a swap that was undone. Never applies by itself. */ onReapply?: (b: UpgradeBackup) => void }

/** Files Lathe replaced, each with a Restore. A file the game has since changed is not restored, and says why. */
export function BackupList({ backups, onRestore, onReapply }: Props) {
  if (!backups.length) return <Text size="sm" c="dimmed">Nothing replaced yet. Backups show up here.</Text>
  return (
    <Stack gap="xs">
      {backups.map((b, i) => (
        <Reveal key={b.id} index={i}>
          <Group justify="space-between" wrap="nowrap" align="flex-start" py="xs">
            <Stack gap={0} style={{ flex: 1, minWidth: 0 }}>
              <Text size="sm" fw={600}>{b.gameName}: {b.file}</Text>
              <Text size="sm" c="dimmed">Replaced {when(b.time)}. The backup is version {b.backedUpVersion}.</Text>
              {b.reverted && <Text size="sm" c="yellow">The swap was undone. {revertedText[b.state]} Apply it again if you still want it.</Text>}
              {!b.canRestore && b.note && <Text size="sm" c="dimmed">{b.note}</Text>}
            </Stack>
            {b.reverted && onReapply
              ? <RowAction onClick={() => onReapply(b)}>Apply again</RowAction>
              : b.canRestore && <RowAction onClick={() => onRestore(b.id)}>Restore</RowAction>}
          </Group>
        </Reveal>
      ))}
    </Stack>
  )
}
