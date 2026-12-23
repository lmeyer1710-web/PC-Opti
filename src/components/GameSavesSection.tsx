import { useEffect, useState } from "react"
import { Badge, Button, Group, Stack, Table, Text } from "@mantine/core"
import { notifications } from "@mantine/notifications"
import { ChangeDialog } from "@/components/ChangeDialog"
import { api, isTauri } from "@/lib/api"
import { sizeText, type GameSaves, type SaveBackup, type SaveListStatus } from "@/lib/gameExtras"

/** Backs up and restores one game's save files. Copies only: nothing is ever deleted. */
export function GameSavesSection({ gameId, gameName }: { gameId: string; gameName: string }) {
  const [status, setStatus] = useState<SaveListStatus | null>(null)
  const [saves, setSaves] = useState<GameSaves | null>(null)
  const [busy, setBusy] = useState(false)
  const [restoring, setRestoring] = useState<SaveBackup | null>(null)
  const fail = (title: string) => (e: unknown) => notifications.show({ color: "red", title, message: String(e) })

  useEffect(() => {
    setSaves(null)
    api.getSaveStatus().then(setStatus).catch(fail("Couldn't read the save list"))
    api.getGameSaves(gameId).then(setSaves).catch(fail("Couldn't look for saves"))
  }, [gameId])

  const download = async () => {
    setBusy(true)
    try { setStatus(await api.downloadSaveList()); setSaves(await api.getGameSaves(gameId)) } catch (e) { fail("Couldn't download the list")(e) } finally { setBusy(false) }
  }
  const backup = async () => {
    setBusy(true)
    try { await api.backupSaves(gameId); setSaves(await api.getGameSaves(gameId)); notifications.show({ title: "Saves backed up", message: `A copy of ${gameName}'s saves is kept. Nothing was changed or deleted.` }) } catch (e) { fail("Couldn't back up")(e) } finally { setBusy(false) }
  }

  if (!status || !saves) return <Text size="sm" c="dimmed">Looking for saves</Text>
  const sample = !isTauri()
  const listed = saves.listDownloaded || status.downloaded

  return (
    <Stack gap="sm">
      {sample && <Badge color="orange" variant="light" w="fit-content">Sample data, not from this PC</Badge>}
      {!listed ? (
        <>
          <Text size="sm">Lathe needs a list of where games keep their saves. Downloading it fetches about 18 MB from GitHub, once, and only when you click. Nothing else is sent.</Text>
          <Group><Button variant="default" onClick={download} loading={busy}>Download the list</Button></Group>
          <Text size="xs" c="dimmed">{status.credit}</Text>
        </>
      ) : !saves.known || saves.folders.length === 0 ? (
        <Text size="sm" c="dimmed">Lathe did not find a save folder for this game.</Text>
      ) : (
        <>
          {saves.folders.map((f) => (
            <Group key={f.path} justify="space-between" wrap="nowrap">
              <Text size="sm" ff="monospace" lineClamp={1} title={f.path}>{f.path}</Text>
              <Text size="sm" c="dimmed" miw={130} ta="right">{f.files} files, {sizeText(f.bytes)}</Text>
            </Group>
          ))}
          <Group justify="space-between">
            <Text size="sm" c={saves.running ? "yellow" : "dimmed"}>{saves.running ? "Close the game to back up or restore its saves." : "A backup copies the files. It never deletes or changes a save."}</Text>
            <Button variant="default" onClick={backup} loading={busy} disabled={saves.running}>Back up saves</Button>
          </Group>
          {saves.backups.length > 0 && (
            <Table verticalSpacing="xs">
              <Table.Tbody>
                {saves.backups.map((b) => (
                  <Table.Tr key={b.dirName}>
                    <Table.Td><Text size="sm">{b.takenAt}</Text></Table.Td>
                    <Table.Td><Text size="sm" c="dimmed">{b.kind === "before-restore" ? "Kept before a restore" : "Backup"}</Text></Table.Td>
                    <Table.Td><Text size="sm" c="dimmed">{b.files} files, {sizeText(b.bytes)}</Text></Table.Td>
                    <Table.Td ta="right"><Button size="compact-sm" variant="default" disabled={saves.running || busy} onClick={() => setRestoring(b)} aria-label={`Restore the backup from ${b.takenAt}`}>Restore</Button></Table.Td>
                  </Table.Tr>
                ))}
              </Table.Tbody>
            </Table>
          )}
        </>
      )}
      <ChangeDialog
        opened={!!restoring}
        onClose={() => setRestoring(null)}
        title={`Restore ${gameName}'s saves`}
        description="Lathe first keeps what is there now as its own backup, so you can switch back. Nothing is deleted."
        changes={restoring ? [{ kind: "setting", target: `${gameName} saves`, from: "As they are now", to: `Backup from ${restoring.takenAt}` }] : []}
        confirmLabel="Restore"
        restorePointOption={false}
        onConfirm={async () => {
          if (!restoring) return
          await api.restoreSaves(gameId, restoring.dirName)
          setSaves(await api.getGameSaves(gameId))
          notifications.show({ title: "Saves restored", message: "Your earlier saves were kept as a backup." })
        }}
      />
    </Stack>
  )
}
