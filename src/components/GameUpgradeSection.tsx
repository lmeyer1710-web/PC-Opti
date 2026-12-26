import { Badge, Group, Stack, Text } from "@mantine/core"
import { BackupList } from "@/components/BackupList"
import { RowAction } from "@/components/RowAction"
import { kindShort, type GameUpgrade, type UpgradeBackup } from "@/lib/upgrades"

interface Props {
  /** The upscaler files found for this game, or undefined when none were found. */
  upgrade: GameUpgrade | undefined
  backups: UpgradeBackup[]
  onPreview: (g: GameUpgrade) => void
  onRestore: (id: string) => void
  /** A swap that was undone: open the preview for this game again. */
  onReapply?: (b: UpgradeBackup) => void
  /** True in the browser, where the files are invented. */
  sample?: boolean
}

/** DLSS, FSR and XeSS files in this one game, the preview button, and the files Lathe replaced here. */
export function GameUpgradeSection({ upgrade, backups, onPreview, onRestore, onReapply, sample }: Props) {
  const offers = upgrade?.files.filter((f) => f.offer).length ?? 0
  return (
    <Stack gap="sm">
      {sample && <Badge color="orange" variant="light" w="fit-content">Sample data, not from this PC</Badge>}
      {!upgrade ? (
        <Text size="sm" c="dimmed">Lathe has not found upscaler files in this game.</Text>
      ) : (
        <Group justify="space-between" wrap="nowrap" align="center">
          <Group gap="xs">{upgrade.files.map((f) => <Badge key={f.file} variant="default" title={f.file}>{kindShort[f.kind]} {f.version}</Badge>)}</Group>
          {upgrade.online
            ? <Text size="sm" c="dimmed">Online game, left alone</Text>
            : offers > 0
              ? <RowAction onClick={() => onPreview(upgrade)}>{offers === 1 ? "Preview" : `Preview ${offers} files`}</RowAction>
              : <Text size="sm" c="dimmed">No upgrades Lathe can verify yet</Text>}
        </Group>
      )}
      {backups.length > 0 && <BackupList backups={backups} onRestore={onRestore} onReapply={onReapply} />}
    </Stack>
  )
}
