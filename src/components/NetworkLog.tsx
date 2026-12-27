import { useState } from "react"
import { Badge, Button, Group, Paper, SegmentedControl, Stack, Switch, Table, Text, Title } from "@mantine/core"
import { StateNote } from "@/components/StateNote"
import { when } from "@/lib/format"
import { localStamp, ms, NET_RANGES, type NetStatus, type NetStats, type NetSummary } from "@/lib/netLog"
import { S } from "@/lib/strings"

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
        <Title order={order}>{S.networkLog.networkQuality}</Title>
        {sample && <Badge color="orange" variant="light">{S.networkLog.sampleDataNotFrom}</Badge>}
      </Group>
      <Paper withBorder p="md">
        <Stack gap="sm">
          <Switch
            label={S.networkLog.recordRouterAndInternet}
            description={`Off until you switch it on. Every 10 seconds Lathe sends one small test to your router and one to ${status.outsideAddress}. Nothing else is sent, and the log stays on this PC.`}
            checked={status.enabled}
            disabled={status.problem != null}
            onChange={(e) => onEnabled(e.currentTarget.checked)}
          />
          {status.problem && <StateNote kind="error">{status.problem}</StateNote>}
          {!status.problem && !status.enabled && empty && <StateNote kind="empty">{S.networkLog.nothingRecordedYetSwitch}</StateNote>}
          {!status.problem && status.enabled && empty && <StateNote kind="loading">{S.networkLog.collectingTheFirstFigures}</StateNote>}
        </Stack>
      </Paper>
      {!empty && summary && (
        <Paper withBorder p="md">
          <Stack gap="sm">
            <Group justify="space-between">
              <Text fw={600}>{summary.first != null && summary.last != null ? `${when(localStamp(summary.first))} to ${when(localStamp(summary.last))}` : "Recorded so far"}</Text>
              <SegmentedControl
                size="xs"
                aria-label={S.networkLog.howFarBack}
                value={String(hours)}
                onChange={(v) => onHours(Number(v))}
                data={NET_RANGES.map((r) => ({ value: String(r.hours), label: r.label }))}
              />
            </Group>
            <Table aria-label={S.networkLog.routerAndInternetChecks}>
              <Table.Thead><Table.Tr><Table.Th>{S.networkLog.checked}</Table.Th><Table.Th ta="right">{S.networkLog.noAnswer}</Table.Th><Table.Th ta="right">{S.networkLog.typical}</Table.Th><Table.Th ta="right">{S.networkLog.slowest5}</Table.Th><Table.Th ta="right">{S.networkLog.worst}</Table.Th><Table.Th ta="right">{S.networkLog.jitter}</Table.Th></Table.Tr></Table.Thead>
              <Table.Tbody>{ROW("Router", summary.router)}{ROW("Internet", summary.internet)}</Table.Tbody>
            </Table>
            <Stack gap={4}>
              <Text fw={600}>{S.networkLog.outages}</Text>
              {summary.notes.length === 0 ? (
                <StateNote kind="empty">{S.networkLog.noOutageInThis}</StateNote>
              ) : (
                summary.notes.map(([t, text]) => <Text key={`${t}-${text}`} size="sm"><Text span fw={600}>{when(localStamp(t))}</Text> {text}</Text>)
              )}
            </Stack>
            <Group>
              {confirm ? (
                <>
                  <Text size="sm">{S.networkLog.deleteEveryRecordedCheck}</Text>
                  <Button variant="default" size="xs" onClick={() => { setConfirm(false); onClear() }}>{S.networkLog.yesClearTheLog}</Button>
                  <Button variant="default" size="xs" onClick={() => setConfirm(false)}>{S.networkLog.keepIt}</Button>
                </>
              ) : (
                <Button variant="default" size="xs" onClick={() => setConfirm(true)}>{S.networkLog.clearTheLog}</Button>
              )}
            </Group>
          </Stack>
        </Paper>
      )}
    </Stack>
  )
}
