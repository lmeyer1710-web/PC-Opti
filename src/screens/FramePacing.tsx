import { useEffect, useRef, useState } from "react"
import { Alert, Button, Group, Paper, Stack, Table, Text } from "@mantine/core"
import { Metric } from "@/components/Metric"
import { PageHeader } from "@/components/PageHeader"
import { FrameMeter, exposureCells, nearestRefresh, referenceMs, type PacingSummary } from "@/lib/framePacing"

const CELLS = 24
const REFRESH_MS = 250
const SHUTTER = 1 / 20
const RATES = [60, 144, 240]

export function FramePacing() {
  const meter = useRef(new FrameMeter())
  const stage = useRef<HTMLDivElement>(null)
  const canvas = useRef<HTMLCanvasElement>(null)
  const [summary, setSummary] = useState<PacingSummary | null>(null)

  useEffect(() => {
    let id = 0
    let n = 0
    const draw = (t: number) => {
      meter.current.add(t)
      const c = canvas.current
      const g = c?.getContext("2d")
      if (c && g) {
        const w = c.clientWidth, h = c.clientHeight
        if (c.width !== w || c.height !== h) { c.width = w; c.height = h }
        g.fillStyle = "#101010"; g.fillRect(0, 0, w, h)
        const cw = w / CELLS, lit = n % CELLS
        // One cell is lit per frame, moving along the row, so a photo with the shutter open for a while shows how many frames it caught.
        g.fillStyle = "#3a3a3a"
        for (let i = 0; i < CELLS; i++) g.fillRect(i * cw + 2, h * 0.4, cw - 4, h * 0.2)
        g.fillStyle = "#f5c400"; g.fillRect(lit * cw + 2, h * 0.4, cw - 4, h * 0.2)
      }
      n++
      id = requestAnimationFrame(draw)
    }
    id = requestAnimationFrame(draw)
    const tick = setInterval(() => setSummary(meter.current.summary()), REFRESH_MS)
    return () => { cancelAnimationFrame(id); clearInterval(tick) }
  }, [])

  const full = () => { void stage.current?.requestFullscreen?.() }

  return (
    <Stack gap="xl" maw={1100}>
      <PageHeader
        title="Frame pacing"
        context={summary ? `This window is drawing at ${nearestRefresh(summary.hz)}.` : "Measuring. Keep this window in front."}
        actions={<Group gap="xs"><Button variant="default" onClick={() => { meter.current.reset(); setSummary(null) }}>Start over</Button><Button onClick={full}>Full screen pattern</Button></Group>}
      />

      <Paper ref={stage} withBorder radius="md" className="pacing-stage" aria-label="Frame pacing pattern">
        <canvas ref={canvas} className="pacing-canvas" />
      </Paper>

      <Group gap="xl" align="flex-start">
        <Metric value={summary ? nearestRefresh(summary.hz) : null} label="Draw rate" size="lg" />
        <Metric value={summary ? summary.medianMs : null} decimals={2} unit=" ms" label="Typical frame" />
        <Metric value={summary ? summary.p99Ms : null} decimals={1} unit=" ms" label="Slowest 1 in 100" />
        <Metric value={summary ? summary.maxMs : null} decimals={1} unit=" ms" label="Longest frame" />
        <Metric value={summary ? `${summary.late} (${(summary.lateShare * 100).toFixed(1)}%)` : null} label="Late frames" />
      </Group>

      <Table withTableBorder>
        <Table.Thead><Table.Tr><Table.Th>Refresh rate</Table.Th><Table.Th>One frame should take</Table.Th><Table.Th>Lit cells in a 1/20 s photo</Table.Th></Table.Tr></Table.Thead>
        <Table.Tbody>
          {RATES.map((hz) => (
            <Table.Tr key={hz}><Table.Td>{hz} Hz</Table.Td><Table.Td>{referenceMs(hz).toFixed(2)} ms</Table.Td><Table.Td>about {exposureCells(SHUTTER, hz)}</Table.Td></Table.Tr>
          ))}
        </Table.Tbody>
      </Table>

      <Alert color="gray" variant="light" title="Check it with a camera">
        <Text size="sm">Press Full screen pattern, set a phone camera to a manual shutter of 1/20 s (a pro or night mode usually allows it), and take a photo of the screen. One yellow cell lights per frame, so the photo shows about as many lit cells as the table says. Noticeably fewer than expected, or gaps in the run, point to frames being repeated or skipped. Press Esc to leave full screen.</Text>
      </Alert>

      <Alert color="gray" variant="light" title="What this can and can't tell you">
        <Text size="sm">The numbers come from when this window is asked to draw, not from what the monitor shows. It cannot prove that a refresh was skipped or repeated on the screen; only the photo can hint at that. A game running full screen on another output can behave differently, and nothing here touches your drivers. Nothing is saved or sent anywhere.</Text>
      </Alert>
    </Stack>
  )
}
