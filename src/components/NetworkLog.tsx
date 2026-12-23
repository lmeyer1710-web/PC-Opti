import { useState } from "react"
import { Badge, Button, Group, Paper, SegmentedControl, Stack, Switch, Table, Text, Title } from "@mantine/core"
import { StateNote } from "@/components/StateNote"
import { when } from "@/lib/format"
import { localStamp, ms, NET_RANGES, type NetStatus, type NetStats, type NetSummary } from "@/lib/netLog"

const ROW = (label: string, s: NetStats) => (
  <Table.Tr key={label}>
    <Table.Td>{label}</Table.Td>
    <Table.Td ta="right">{s.sent === 0 ? "not tested" : `${s.lost} of ${s.sent} (${s.lossPercent}%)`}</Table.Td>
    <Table.Td ta="right">{ms(s.medianMs)}</Table.Td>
    <Table.Td ta="right">{ms(s.p95Ms)}</Table.Td>
    <Table.Td ta="right">{ms(s.worstMs)}</Table.Td>
    <Table.Td ta="right">{s.jitterMs == null ? "n/a" : `${s.jitterMs} ms`}</Table.Td>
  </Table.Tr>
)

/**
 * The network quality log: whether the router and one public address answered, how fast, and when they did not.
 * Off until the person switches it on. It sends two small tests every ten seconds and nothing else; the words say
 * so. An outage points at a place ("points past your router") and never states a cause.
 */
export function NetworkLog({ status, summary, hours, onHours, onEnabled, onClear, sample, order = 2 }: {
  status: NetStatus
  summary: NetSummary | null
  hours: number
  onHours: (hours: number) => void
  onEnabled: (enabled: boolean) => void
  onClear: () => void
  sample?: boolean
  order?: 2 | 3
}) {
  const [confirm, setConfirm] = useState(false)
  const empty = !summary || (summary.router.sent === 0 && summary.internet.sent === 0)
  return (
    <Stack gap="sm">
      <Group justify="space-between" align="baseline" px="md">
        <Title order={order}>Network quality</Title>
        {sample && <Badge color="orange" variant="light">Sample data, not from this PC</Badge>}
      </Group>
      <Paper withBorder p="md">
        <Stack gap="sm">
          <Switch
            label="Record router and internet checks"
            description={`Off until you switch it on. Every 10 seconds Lathe sends one small test to your router and one to ${status.outsideAddress}. Nothing else is sent, and the log stays on this PC.`}
            checked={status.enabled}
            disabled={status.problem != null}
            onChange={(e) => onEnabled(e.currentTarget.checked)}
          />
          {status.problem && <StateNote kind="error">{status.problem}</StateNote>}
          {!status.problem && !status.enabled && empty && <StateNote kind="empty">Nothing recorded yet. Switch it on to find out whether drops come from the router or from further out.</StateNote>}
          {!status.problem && status.enabled && empty && <StateNote kind="loading">Collecting. The first figures appear after about a minute.</StateNote>}
        </Stack>
      </Paper>
      {!empty && summary && (
        <Paper withBorder p="md">
          <Stack gap="sm">
            <Group justify="space-between">
              <Text fw={600}>{summary.first != null && summary.last != null ? `${when(localStamp(summary.first))} to ${when(localStamp(summary.last))}` : "Recorded so far"}</Text>
              <SegmentedControl
                size="xs"
                aria-label="How far back"
                value={String(hours)}
                onChange={(v) => onHours(Number(v))}
                data={NET_RANGES.map((r) => ({ value: String(r.hours), label: r.label }))}
              />
            </Group>
            <Table aria-label="Router and internet checks">
              <Table.Thead><Table.Tr><Table.Th>Checked</Table.Th><Table.Th ta="right">No answer</Table.Th><Table.Th ta="right">Typical</Table.Th><Table.Th ta="right">Slowest 5%</Table.Th><Table.Th ta="right">Worst</Table.Th><Table.Th ta="right">Jitter</Table.Th></Table.Tr></Table.Thead>
              <Table.Tbody>{ROW("Router", summary.router)}{ROW("Internet", summary.internet)}</Table.Tbody>
            </Table>
            <Stack gap={4}>
              <Text fw={600}>Outages</Text>
              {summary.notes.length === 0 ? (
                <StateNote kind="empty">No outage in this time. A few lost tests in a row are counted in the figures above, not as an outage.</StateNote>
              ) : (
                summary.notes.map(([t, text]) => <Text key={`${t}-${text}`} size="sm"><Text span fw={600}>{when(localStamp(t))}</Text> {text}</Text>)
              )}
            </Stack>
            <Group>
              {confirm ? (
                <>
                  <Text size="sm">Delete every recorded check?</Text>
                  <Button variant="default" size="xs" onClick={() => { setConfirm(false); onClear() }}>Yes, clear the log</Button>
                  <Button variant="default" size="xs" onClick={() => setConfirm(false)}>Keep it</Button>
                </>
              ) : (
                <Button variant="default" size="xs" onClick={() => setConfirm(true)}>Clear the log</Button>
              )}
            </Group>
          </Stack>
        </Paper>
      )}
    </Stack>
  )
}
