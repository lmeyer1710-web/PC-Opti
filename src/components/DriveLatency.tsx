import { useEffect, useState } from "react"
import { Badge, Button, Group, SegmentedControl, Stack, Switch, Table, Text, Title } from "@mantine/core"
import { notifications } from "@mantine/notifications"
import { ChangeDialog } from "@/components/ChangeDialog"
import { TrendChart } from "@/components/TrendChart"
import { api, isTauri } from "@/lib/api"
import { msText, type DriveLatencyStatus, type DriveLatencyView, type Figures } from "@/lib/driveLatency"

const RANGES = [{ value: "1", label: "Last hour" }, { value: "24", label: "Last day" }, { value: "168", label: "Last week" }]
const when = (t: number) => new Date(t * 1000).toLocaleString([], { day: "numeric", month: "short", hour: "2-digit", minute: "2-digit" })

function FigureRow({ label, f }: { label: string; f: Figures }) {
  return (
    <Table.Tr>
      <Table.Td>{label}</Table.Td>
      <Table.Td>{msText(f.medianMs)}</Table.Td>
      <Table.Td>{msText(f.p95Ms)}</Table.Td>
      <Table.Td>{msText(f.worstMs)}</Table.Td>
      <Table.Td c="dimmed">{f.intervals} of the intervals</Table.Td>
    </Table.Tr>
  )
}

/** Disk response time over time, from Windows' own counters. Opt-in; numbers and times only; no verdicts. */
export function DriveLatency() {
  const [status, setStatus] = useState<DriveLatencyStatus | null>(null)
  const [hours, setHours] = useState("24")
  const [views, setViews] = useState<DriveLatencyView[] | null>(null)
  const [clearing, setClearing] = useState(false)
  const fail = (title: string) => (e: unknown) => notifications.show({ color: "red", title, message: String(e) })

  useEffect(() => { api.getDriveLatencyStatus().then(setStatus).catch(fail("Couldn't read the drive latency setting")) }, [])
  useEffect(() => {
    if (!status?.enabled) { setViews(null); return }
    api.getDriveLatency(Number(hours)).then(setViews).catch(fail("Couldn't read the drive latency log"))
  }, [status?.enabled, hours])

  const toggle = (on: boolean) => api.setDriveLatency(on).then(setStatus).catch(fail("Couldn't change drive latency"))

  return (
    <Stack gap="lg">
      <Stack gap="xs">
        <Switch
          label="Record drive latency"
          description="While this is on, Lathe reads Windows' own disk counters every 30 seconds and keeps numbers and times only, on this PC. Nothing is installed and nothing is sent. It is off until you turn it on."
          checked={!!status?.enabled}
          disabled={!status}
          onChange={(e) => toggle(e.currentTarget.checked)}
        />
        {status?.problem && <Text size="sm" c="red">{status.problem}</Text>}
        {!isTauri() && <Badge color="orange" variant="light" w="fit-content">Sample data, not from this PC</Badge>}
      </Stack>

      {status?.enabled && (
        <Group justify="space-between">
          <SegmentedControl size="xs" aria-label="Time range" value={hours} onChange={setHours} data={RANGES} />
          <Button variant="default" size="compact-sm" onClick={() => setClearing(true)}>Clear history</Button>
        </Group>
      )}

      {status?.enabled && views && views.length === 0 && <Text size="sm" c="dimmed">Nothing recorded in this time range yet. Figures appear after the first few minutes.</Text>}

      {status?.enabled && views?.map((v) => (
        <Stack key={v.drive} gap="sm">
          <Title order={3}>{v.drive}</Title>
          <Table verticalSpacing="xs">
            <Table.Thead><Table.Tr><Table.Th>Average response</Table.Th><Table.Th>Typical</Table.Th><Table.Th>Slowest 5 in 100</Table.Th><Table.Th>Worst</Table.Th><Table.Th>Seen in</Table.Th></Table.Tr></Table.Thead>
            <Table.Tbody>
              <FigureRow label="Reads" f={v.read} />
              <FigureRow label="Writes" f={v.write} />
            </Table.Tbody>
          </Table>
          <TrendChart
            label={`${v.drive} response time over the selected range`}
            unit=" ms"
            height={200}
            data={v.timeline.map((b, i) => ({ i, Reads: b.readP95Ms, Writes: b.writeP95Ms }))}
            series={[{ name: "Reads", color: "lathe.5" }, { name: "Writes", color: "gray.5" }]}
          />
          {v.slowest.length > 0 && (
            <Stack gap={2}>
              <Text size="sm" fw={600}>Slowest moments</Text>
              {v.slowest.map((s) => <Text key={`${s.t}${s.kind}`} size="sm" c="dimmed">{when(s.t)} · {s.kind === "read" ? "Reads" : "Writes"} averaged {s.ms.toFixed(1)} ms</Text>)}
            </Stack>
          )}
        </Stack>
      ))}

      {status?.enabled && <Text size="xs" c="dimmed">Each figure is Windows' average over a 30 second interval, not a single operation, and an idle interval shows "No activity" rather than zero. Lathe does not rate these figures. Compare a drive with its own history.</Text>}

      <ChangeDialog
        opened={clearing}
        onClose={() => setClearing(false)}
        title="Clear the drive latency history"
        description="This deletes the numbers Lathe has recorded about your drives. Recording carries on if it is switched on."
        changes={[]}
        confirmLabel="Clear history"
        restorePointOption={false}
        danger
        onConfirm={async () => { await api.clearDriveLatency(); setViews(await api.getDriveLatency(Number(hours))) }}
      />
    </Stack>
  )
}
