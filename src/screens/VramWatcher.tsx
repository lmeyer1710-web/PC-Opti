import { useEffect, useState } from "react"
import { Alert, Badge, Button, Group, Stack, Text } from "@mantine/core"
import { Metric } from "@/components/Metric"
import { PageHeader } from "@/components/PageHeader"
import { api, isTauri } from "@/lib/api"
import { VramWatch, type Trend } from "@/lib/vramTrend"

const EVERY_MS = 15_000

// One watcher for the life of the app, so readings keep coming after you leave this screen. It lives in memory only.
const watch = new VramWatch()
let timer: ReturnType<typeof setInterval> | null = null
let last: { usedMb: number | null; totalMb: number | null; note: string } | null = null

async function sample() {
  try {
    const v = await api.getVram()
    last = { usedMb: v.usedMb, totalMb: v.totalMb, note: v.note }
    if (v.state !== "notMeasured" && v.usedMb !== null) watch.add(Date.now(), v.usedMb)
  } catch { /* a failed reading is skipped, not counted as zero */ }
}

function ensureRunning() {
  if (timer) return
  void sample()
  timer = setInterval(sample, EVERY_MS)
}

const gbText = (mb: number) => `${(mb / 1024).toFixed(1)} GB`

export function VramWatcher() {
  const [, tick] = useState(0)
  useEffect(() => {
    ensureRunning()
    const id = setInterval(() => tick((n) => n + 1), 2000)
    return () => clearInterval(id)
  }, [])
  const trend: Trend | null = watch.trend()

  const context = !last || last.usedMb === null
    ? "Reading graphics memory..."
    : !trend ? "Collecting readings. A trend needs about half an hour."
      : trend.verdict === "rising" ? "Graphics memory has been climbing steadily."
        : trend.verdict === "steady" ? "Graphics memory is steady." : "Graphics memory is moving up and down, with no steady climb."

  return (
    <Stack gap="xl" maw={1100}>
      <PageHeader title="GPU memory watcher" context={context} actions={<Button variant="default" onClick={() => { watch.reset(); tick((n) => n + 1) }}>Start over</Button>} />
      {!isTauri() && <Group gap="sm"><Badge color="orange" variant="light">Sample numbers, not your PC</Badge><Text size="sm" c="dimmed">Shown because the app is running in a browser.</Text></Group>}
      <Group gap="xl" align="flex-start">
        <Metric value={last?.usedMb == null ? null : gbText(last.usedMb)} label="In use now" size="lg" />
        <Metric value={last?.totalMb == null ? null : gbText(last.totalMb)} label="Installed" />
        <Metric value={trend ? `${trend.mbPerHour >= 0 ? "+" : ""}${Math.round(trend.mbPerHour)} MB an hour` : null} label="Trend" />
        <Metric value={trend ? `${trend.spanMinutes} min` : null} label="Watched for" />
      </Group>
      {trend?.verdict === "rising" && (
        <Alert color="yellow" title="It hasn't been given back">
          <Text size="sm">Graphics memory went from {gbText(trend.fromMb)} to {gbText(trend.toMb)} over {trend.spanMinutes} minutes without dropping. Some game or app may not be releasing it. Lathe can't tell which one. Closing programs one at a time and watching whether it falls is the way to find out.</Text>
        </Alert>
      )}
      <Alert color="gray" variant="light" title="What this can and can't tell you">
        <Text size="sm">This reads graphics memory for the whole PC, not one program's number, because the per-program counter is known to mislead. So it can say memory is climbing but never who is holding it. Games often fill memory on purpose, so a single jump when one starts is not flagged, and memory that was later given back is not either. I know of no data on how common real leaks are, so treat a warning as a reason to look, not a fault. It only watches while Lathe is open, and readings are kept in memory only, nothing is saved or sent.</Text>
      </Alert>
    </Stack>
  )
}
