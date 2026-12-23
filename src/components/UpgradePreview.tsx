import { useEffect, useState } from "react"
import { Alert, Button, Checkbox, Drawer, Group, Stack, Text } from "@mantine/core"
import { kindName, shortHash, type GameUpgrade } from "@/lib/upgrades"

interface Props {
  game: GameUpgrade | null
  onClose: () => void
  /** Replaces the chosen files, one at a time. */
  onApply: (game: GameUpgrade, files: string[]) => Promise<void>
}

/** Everything that will change, before anything does: old and new version and hash, where the backup goes. */
export function UpgradePreview({ game, onClose, onApply }: Props) {
  const offers = game?.files.filter((f) => f.offer) ?? []
  const [picked, setPicked] = useState<string[]>([])
  const [busy, setBusy] = useState(false)
  useEffect(() => { setPicked(offers.map((f) => f.file)); setBusy(false) }, [game]) // eslint-disable-line react-hooks/exhaustive-deps

  const apply = async () => {
    if (!game) return
    setBusy(true)
    try { await onApply(game, picked) } finally { setBusy(false) }
    onClose()
  }

  return (
    <Drawer opened={!!game} onClose={onClose} position="right" size="lg" title={<Text fw={600}>{game ? `Replace files in ${game.name}` : ""}</Text>}>
      {game && (
        <Stack gap="lg">
          <Text size="sm" c="dimmed">
            Newer files sometimes look better and sometimes break a game. Lathe makes no promise about speed or quality. The old file is backed up first, and Restore puts it back.
          </Text>
          {game.running && <Alert color="orange" variant="light" title="Close the game first">Lathe never changes files while the game is running.</Alert>}
          {game.files.map((f) => (
            <Stack key={f.file} gap={2}>
              {f.offer ? (
                <Checkbox
                  checked={picked.includes(f.file)}
                  onChange={(e) => setPicked((p) => (e.currentTarget.checked ? [...p, f.file] : p.filter((x) => x !== f.file)))}
                  label={<Text size="sm" fw={600}>{kindName[f.kind]} ({f.file})</Text>}
                />
              ) : <Text size="sm" fw={600}>{kindName[f.kind]} ({f.file})</Text>}
              <Text size="sm" c="dimmed">Now {f.version} (hash {shortHash(f.sha256)})</Text>
              {f.offer ? (
                <>
                  <Text size="sm">To {f.offer.newVersion} (hash {shortHash(f.offer.newSha256)})</Text>
                  <Text size="sm" c="dimmed">{f.offer.source}. It is signed by its maker and on Lathe's list of known files. Backup goes to {f.offer.backupDir}</Text>
                </>
              ) : <Text size="sm" c="dimmed">{f.refusal ?? "Nothing to replace."}</Text>}
            </Stack>
          ))}
          <Group justify="flex-end">
            <Button variant="default" onClick={onClose}>Cancel</Button>
            <Button onClick={apply} loading={busy} disabled={game.running || picked.length === 0}>{`Replace ${picked.length === 1 ? "1 file" : `${picked.length} files`}`}</Button>
          </Group>
        </Stack>
      )}
    </Drawer>
  )
}
