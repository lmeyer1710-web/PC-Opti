import { notifications } from "@mantine/notifications"
import { useEffect, useState } from "react"
import { Button, Stack, Table, Tabs, Text } from "@mantine/core"
import { ChangeDialog } from "@/components/ChangeDialog"
import { kindLabel, shortTarget } from "@/components/ChangeList"
import { PageHeader } from "@/components/PageHeader"
import { api, type LogEntry, type RestorePoint } from "@/lib/api"

export function RestoreLog() {
  const [points, setPoints] = useState<RestorePoint[]>([])
  const [log, setLog] = useState<LogEntry[]>([])
  const [busy, setBusy] = useState(false)
  const [restoring, setRestoring] = useState<RestorePoint | null>(null)

  const load = async () => {
    try { setPoints(await api.getRestorePoints()) } catch (e) { notifications.show({ color: "red", title: "Couldn't list restore points", message: String(e) }) }
    try { setLog(await api.getLog()) } catch (e) { notifications.show({ color: "red", title: "Couldn't read the change log", message: String(e) }) }
  }
  useEffect(() => { load() }, [])

  const create = async () => { setBusy(true); await api.createRestorePoint(); await load(); setBusy(false) }
  const revert = async (id: string) => { await api.revert(id); await load() }

  return (
    <Stack gap="lg" maw={1100}>
      <PageHeader
        title="Restore & log"
        context={points[0] ? `Latest restore point ${points[0].created.slice(5, 16).replace("-", "/")}` : "No restore points yet"}
        actions={<Button onClick={create} loading={busy}>Create restore point</Button>}
      />
      <Tabs defaultValue="log">
        <Tabs.List mb="md">
          <Tabs.Tab value="log">Changes</Tabs.Tab>
          <Tabs.Tab value="points">Restore points</Tabs.Tab>
        </Tabs.List>

        <Tabs.Panel value="log">
          <Table layout="fixed">
            <Table.Thead>
              <Table.Tr>
                <Table.Th w="17%">When</Table.Th>
                <Table.Th>Setting</Table.Th>
                <Table.Th w="26%">Change</Table.Th>
                <Table.Th w="12%" />
              </Table.Tr>
            </Table.Thead>
            <Table.Tbody>
              {log.map((l) => (
                <Table.Tr key={l.id} opacity={l.reverted ? 0.5 : 1}>
                  <Table.Td c="dimmed">{l.time.slice(5, 16)}</Table.Td>
                  <Table.Td>
                    <Text size="sm" truncate="end" title={`${kindLabel[l.area]}: ${l.target}`}>{shortTarget(l.target)}</Text>
                  </Table.Td>
                  <Table.Td><Text size="sm" truncate="end"><Text span c="dimmed">{l.from}</Text> → {l.to}</Text></Table.Td>
                  <Table.Td ta="right">
                    {l.reverted ? <Text size="sm" c="dimmed">Reverted</Text> : <Button size="xs" variant="subtle" color="gray" onClick={() => revert(l.id)}>Revert</Button>}
                  </Table.Td>
                </Table.Tr>
              ))}
            </Table.Tbody>
          </Table>
        </Tabs.Panel>

        <Tabs.Panel value="points">
          <Table layout="fixed">
            <Table.Thead>
              <Table.Tr>
                <Table.Th w="20%">Created</Table.Th>
                <Table.Th>Description</Table.Th>
                <Table.Th w="12%" ta="right">Size</Table.Th>
                <Table.Th w="12%" />
              </Table.Tr>
            </Table.Thead>
            <Table.Tbody>
              {points.map((p) => (
                <Table.Tr key={p.id}>
                  <Table.Td c="dimmed">{p.created.slice(0, 16)}</Table.Td>
                  <Table.Td>{p.description}</Table.Td>
                  <Table.Td ta="right" c="dimmed">{p.sizeMb > 0 ? `${p.sizeMb} MB` : ""}</Table.Td>
                  <Table.Td ta="right"><Button size="xs" variant="subtle" color="red" onClick={() => setRestoring(p)}>Restore</Button></Table.Td>
                </Table.Tr>
              ))}
            </Table.Tbody>
          </Table>
        </Tabs.Panel>
      </Tabs>

      <ChangeDialog
        opened={!!restoring}
        onClose={() => setRestoring(null)}
        title="Restore this PC?"
        description={`Windows restarts and returns system settings to ${restoring?.created.slice(0, 16)} (${restoring?.description}). Your files are not touched; programs installed since then are removed.`}
        changes={[]}
        restorePointOption={false}
        danger
        confirmLabel="Restore and restart"
        onConfirm={async () => { if (restoring) await api.restore(restoring.id) }}
      />
    </Stack>
  )
}
