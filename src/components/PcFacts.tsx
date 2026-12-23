import { useEffect, useState, type ReactNode } from "react"
import { Badge, Button, Stack, Table, Text, Title } from "@mantine/core"
import { notifications } from "@mantine/notifications"
import { api, isTauri } from "@/lib/api"
import { gb, modeText, type FastStartupView, type PageFileView, type RestoreCheckView, type VramView, type VramWatchView } from "@/lib/pcFacts"

interface Row { id: string; label: string; body: ReactNode }

/** Run a read; a build that does not have the command, or a read that fails, leaves the row out rather than guessing. */
const load = <T,>(read: () => Promise<T>, set: (v: T) => void, miss?: () => void) => { read().then(set, () => miss?.()) }

const lines = (main: string, ...more: (string | null | undefined)[]) => (
  <Stack gap={2}>
    <Text size="sm">{main}</Text>
    {more.filter(Boolean).map((t) => <Text key={t} size="sm" c="dimmed">{t}</Text>)}
  </Stack>
)

/** Facts about this PC that Lathe words but never changes. No score, no verdict, no fix button. */
export function PcFacts() {
  const [fast, setFast] = useState<FastStartupView | null>(null)
  const [page, setPage] = useState<PageFileView | null>(null)
  const [vram, setVram] = useState<VramView | null>(null)
  const [watch, setWatch] = useState<VramWatchView | null>(null)
  const [restore, setRestore] = useState<RestoreCheckView | null>(null)
  const [missed, setMissed] = useState(0)
  useEffect(() => {
    const miss = () => setMissed((n) => n + 1)
    // One reading now and one every five minutes while this page is open: the history only grows while Lathe is running.
    const sample = () => load(api.vramWatchSample, setWatch)
    sample()
    const timer = window.setInterval(sample, 5 * 60 * 1000)
    load(api.getFastStartup, setFast, miss); load(api.getPageFile, setPage, miss); load(api.getVram, setVram, miss); load(api.getRestoreCheck, setRestore, miss)
    return () => window.clearInterval(timer)
  }, [])

  const makePoint = async () => {
    try { await api.createRestorePoint(); notifications.show({ message: "Restore point created" }); load(api.getRestoreCheck, setRestore) }
    catch (e) { notifications.show({ color: "red", title: "Could not create a restore point", message: e instanceof Error ? e.message : String(e) }) }
  }

  const rows: Row[] = []
  if (fast) rows.push({ id: "fast", label: "Shut down", body: lines(fast.message, fast.note) })
  if (page) {
    const used = page.commitPercent === null ? null : `Memory use is ${page.commitPercent.toFixed(0)}% of what Windows can promise (${gb(page.commitUsed)} of ${gb(page.commitLimit)}).`
    rows.push({ id: "page", label: "Page file", body: lines(`${modeText[page.mode]}. ${gb(page.ramBytes)} of RAM Windows can use.`, used, page.warning, ...page.notes) })
  }
  if (vram) rows.push({ id: "vram", label: "Graphics memory", body: lines(vram.note) })
  if (watch) rows.push({ id: "vramwatch", label: "Graphics memory, last day", body: lines(watch.note, watch.state === "notEnough" ? "Lathe only records while it is open." : null) })
  if (restore) {
    rows.push({
      id: "restore",
      label: "Restore point",
      body: (
        <Stack gap="xs" align="flex-start">
          {lines(restore.message, restore.newestDescription && restore.newest ? `Newest: ${restore.newestDescription}, ${restore.newest}.` : null)}
          {restore.offerCreate && <Button size="xs" variant="default" onClick={makePoint}>Create a restore point</Button>}
        </Stack>
      ),
    })
  }
  if (!rows.length) return null
  return (
    <Stack gap="xs">
      <Title order={2}>More about this PC</Title>
      {!isTauri() && <Badge color="orange" variant="light" w="fit-content">Sample data, not from this PC</Badge>}
      <Table aria-label="More about this PC" layout="fixed" highlightOnHover={false}>
        <Table.Tbody>
          {rows.map((r) => (
            <Table.Tr key={r.id}>
              <Table.Th w="22%" fw={500}>{r.label}</Table.Th>
              <Table.Td>{r.body}</Table.Td>
            </Table.Tr>
          ))}
        </Table.Tbody>
      </Table>
      {missed > 0 && <Text size="sm" c="dimmed">{missed === 1 ? "One detail" : `${missed} details`} could not be read on this PC, so {missed === 1 ? "it is" : "they are"} left out.</Text>}
    </Stack>
  )
}
