import { useEffect, useRef, useState } from "react"
import { Alert, Button, Group, Paper, Stack, Text } from "@mantine/core"
import { Metric } from "@/components/Metric"
import { PageHeader } from "@/components/PageHeader"
import { RateMeter, bucketFor, type RateSummary } from "@/lib/mouseRate"

/** How often the numbers on screen are refreshed. The measuring itself sees every report. */
const REFRESH_MS = 250

export function MouseTest() {
  const meter = useRef(new RateMeter())
  const [summary, setSummary] = useState<RateSummary | null>(null)
  const [moved, setMoved] = useState(false)
  const raw = typeof window !== "undefined" && "onpointerrawupdate" in window

  useEffect(() => {
    const id = setInterval(() => setSummary(meter.current.summary()), REFRESH_MS)
    return () => clearInterval(id)
  }, [])

  // Raw updates arrive as the mouse reports; plain moves are held back to once a frame. Each carries the earlier ones it merged.
  // React has no prop for the raw event, so the listener is attached to the box itself.
  const box = useRef<HTMLDivElement>(null)
  useEffect(() => {
    const el = box.current
    if (!el) return
    const onMove = (e: PointerEvent) => {
      if (e.pointerType !== "mouse") return
      setMoved(true)
      const list = e.getCoalescedEvents?.() ?? []
      if (list.length) for (const c of list) meter.current.add(c.timeStamp)
      else meter.current.add(e.timeStamp)
    }
    const type = raw ? "pointerrawupdate" : "pointermove"
    el.addEventListener(type, onMove as EventListener)
    return () => el.removeEventListener(type, onMove as EventListener)
  }, [raw])

  const context = !moved
    ? "Move your mouse over the box below to see how often it reports."
    : summary ? "Keep moving. Quick circles work best." : "Keep moving, collecting enough reports to measure."

  return (
    <Stack gap="xl" maw={1100}>
      <PageHeader title="Mouse test" context={context} actions={<Button variant="default" onClick={() => { meter.current.reset(); setSummary(null); setMoved(false) }}>Start over</Button>} />

      <Paper
        ref={box} withBorder radius="md" h={260} p="md"
        style={{ touchAction: "none", cursor: "crosshair", display: "grid", placeItems: "center" }}
        aria-label="Move the mouse here"
      >
        <Text c="dimmed">{summary ? "Keep moving" : "Move the mouse here"}</Text>
      </Paper>

      <Group gap="xl" align="flex-start">
        <Metric value={summary ? bucketFor(summary.hz) : null} label="Reports a second" size="lg" />
        <Metric value={summary ? summary.medianGapMs : null} decimals={2} unit=" ms" label="Typical gap" />
        <Metric value={summary ? summary.p99GapMs : null} decimals={1} unit=" ms" label="Slowest 1 in 100" />
        <Metric value={summary ? summary.maxGapMs : null} decimals={1} unit=" ms" label="Longest gap" />
        <Metric value={summary ? `${summary.late} (${(summary.lateShare * 100).toFixed(1)}%)` : null} label="Late reports" />
      </Group>

      <Alert color="gray" variant="light" title="What this can and can't tell you">
        <Text size="sm">This measures how often this window receives your mouse's reports. Windows or the browser layer can combine reports, so it can read lower than the mouse really sends, and a high reading doesn't make a mouse better. A report counts as late when it comes in more than twice as slowly as usual. Pauses in your movement are left out. Nothing is saved or sent anywhere.</Text>
        {!raw && <Text size="sm" mt="xs">This window can only see mouse movement once a frame, so a fast mouse will read lower than it is here.</Text>}
      </Alert>
    </Stack>
  )
}
