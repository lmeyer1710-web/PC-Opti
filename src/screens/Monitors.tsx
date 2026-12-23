import { useEffect, useState } from "react"
import { Alert, Badge, Group, List, Paper, Stack, Table, Text } from "@mantine/core"
import { Metric } from "@/components/Metric"
import { PageHeader } from "@/components/PageHeader"
import { getMonitors, isTauri, type MonitorEntry } from "@/lib/api"

const hz = (v: number) => `${Math.round(v)} Hz`

function Card({ e, n }: { e: MonitorEntry; n: number }) {
  const v = e.view
  return (
    <Paper withBorder radius="md" p="lg">
      <Stack gap="md">
        <Text fw={600}>{v?.name ?? `Monitor ${n}`}{v ? <Text span c="dimmed"> ({v.maker}, {v.year})</Text> : null}</Text>
        <Group gap="xl" align="flex-start">
          <Metric value={`${e.width} x ${e.height}`} label="Running at" />
          <Metric value={e.currentHz === null ? null : hz(e.currentHz)} label="Refresh now" />
          <Metric value={v?.bestHzHere == null ? null : hz(v.bestHzHere)} label="Fastest it lists here" />
          <Metric value={v?.refreshRange ? `${v.refreshRange[0]} to ${v.refreshRange[1]} Hz` : null} label="Its stated range" />
          <Metric value={v ? (v.hdrSupported ? (v.maxNits ? `Yes, up to ${Math.round(v.maxNits)} nits` : "Yes") : "No") : null} label="HDR listed" />
        </Group>
        {e.note && <Alert color="orange" title="Its table couldn't be read">{e.note}</Alert>}
        {v && v.hints.length > 0 && <List size="sm" spacing="xs">{v.hints.map((h) => <List.Item key={h}>{h}</List.Item>)}</List>}
        {v && !v.checksumOk && <Text size="sm" c="dimmed">The monitor's table has a checksum error, so some of it may be wrong.</Text>}
        {v && v.topModes.length > 0 && (
          <Table withTableBorder>
            <Table.Thead><Table.Tr><Table.Th>Mode it lists</Table.Th><Table.Th>Refresh</Table.Th></Table.Tr></Table.Thead>
            <Table.Tbody>{v.topModes.map((m) => <Table.Tr key={`${m.width}x${m.height}@${Math.round(m.hz)}`}><Table.Td>{m.width} x {m.height}</Table.Td><Table.Td>{hz(m.hz)}</Table.Td></Table.Tr>)}</Table.Tbody>
          </Table>
        )}
      </Stack>
    </Paper>
  )
}

export function Monitors() {
  const [list, setList] = useState<MonitorEntry[] | null>(null)
  const [err, setErr] = useState<string | null>(null)
  useEffect(() => { getMonitors().then(setList).catch((e) => setErr(String(e))) }, [])

  return (
    <Stack gap="xl" maw={1100}>
      <PageHeader title="Monitors" context="What each monitor says it can do, next to what Windows is running it at. Helps with 'why can't I pick 144 Hz'." />
      {!isTauri() && <Group gap="sm"><Badge color="orange" variant="light">Sample monitor, not yours</Badge><Text size="sm" c="dimmed">Shown because the app is running in a browser. The desktop app reads your own monitors.</Text></Group>}
      {err && <Alert color="orange" title="Monitors can't be read">{err}</Alert>}
      {list && list.length === 0 && <Text c="dimmed">Windows reported no monitors that are switched on.</Text>}
      {list?.map((e, i) => <Card key={i} e={e} n={i + 1} />)}
      <Alert color="gray" variant="light" title="What this can and can't tell you">
        <Text size="sm">The list is what the monitor claims, not what it can really do with your cable, dock or graphics card, so a hint is a place to look, not a diagnosis. Nothing is changed, and the monitor's name and maker stay on this PC. They are never put in a scan or sent anywhere.</Text>
      </Alert>
    </Stack>
  )
}
