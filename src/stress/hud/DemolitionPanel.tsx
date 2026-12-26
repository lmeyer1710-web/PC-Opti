import { Group, Paper, Progress, Select, Stack, Stat, Text } from "@mantine/core"
import { useRef } from "react"
import type { DemoInfo } from "../demo"
import { threadsFor } from "../physics-host"
import { stressStore } from "../state"
import { RENDER_PRESETS } from "../upscale"

/** The yard: charges left as the big number, then what is standing and how much of it still holds together. */
export function DemolitionPanel({ d }: { d: DemoInfo }) {
  // Joints holding against the most seen since the yard was last built, so the bar empties as things come apart.
  const most = useRef(0)
  if (d.joints > most.current || (d.chargesLeft === d.maxCharges && d.joints !== most.current)) most.current = d.joints
  const holding = most.current ? Math.round((d.joints / most.current) * 100) : 100
  const rows: [string, string][] = [
    ["Pieces", String(d.pieces)],
    ["Separate bodies", String(d.bodies)],
    ["Debris", `${d.debris}, up to ${d.debrisCap}`],
    ["Detail", String(d.detail)],
    ["Physics threads", d.threadsMax > 1 ? `${d.threads} of ${d.threadsMax}` : "1 (main)"],
  ]
  const scales = Object.entries(RENDER_PRESETS).map(([value, p]) => ({ value, label: p.label }))
  const threads = [
    { value: "auto", label: `Auto (up to ${threadsFor("auto")})` },
    { value: "main", label: "Main thread only" },
    ...[2, 4, 6, 8, 12].map((n) => ({ value: String(n), label: `Up to ${n}` })),
  ]
  return (
    <Paper w={250} aria-label="Demolition">
      <Stack gap={6}>
        <Stat size="lg">
          <Stat.Value c={d.chargesLeft ? undefined : "dimmed"}>{d.chargesLeft}</Stat.Value>
          <Stat.Label>charges left of {d.maxCharges}</Stat.Label>
        </Stat>
        <Stack gap={2}>
          <Group justify="space-between" wrap="nowrap">
            <Text size="xs" c="dimmed">Joints holding</Text>
            <Text size="xs" ff="monospace" fw={700}>{d.joints}</Text>
          </Group>
          <Progress value={holding} aria-label="Joints still holding" />
        </Stack>
        <Stack gap={2}>
          {rows.map(([k, v]) => (
            <Group key={k} justify="space-between" wrap="nowrap">
              <Text size="xs" c="dimmed">{k}</Text>
              <Text size="xs" ff="monospace" fw={700}>{v}</Text>
            </Group>
          ))}
        </Stack>
        <Select size="xs" label="Render scale" data={scales} value={d.render} allowDeselect={false} onChange={(v) => v && stressStore.controls.setRenderPreset(v)} />
        <Select size="xs" label="Physics threads" description="Changing this builds the block again" data={threads} value={d.threadSetting} allowDeselect={false} onChange={(v) => v && stressStore.controls.setThreads(v)} />
      </Stack>
    </Paper>
  )
}
