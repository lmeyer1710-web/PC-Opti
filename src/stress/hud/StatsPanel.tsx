import { Badge, Group, Paper, Stack, Text } from "@mantine/core"
import { isTauri } from "@/lib/api"
import type { HudState } from "./useStress"

const reading = (v: number | null | undefined, unit: string) => (v == null ? "Not available" : `${Math.round(v)} ${unit}`)

export function StatsPanel({ s }: { s: HudState }) {
  const fps = s.frameMs > 0 ? Math.round(1000 / s.frameMs) : null
  const rows: [string, string][] = [
    ["Frame rate", fps == null ? "Measuring" : `${fps} fps`],
    ["Frame time", s.frameMs > 0 ? `${s.frameMs.toFixed(1)} ms` : "Measuring"],
    ["GPU temperature", reading(s.gpuTemp, "°C")],
    ["CPU temperature", reading(s.cpuTemp, "°C")],
    ["Fan speed", reading(s.fanRpm, "rpm")],
    ["Cars and people", `${s.cars} and ${s.pedestrians}`],
  ]
  return (
    <Paper withBorder p="sm" w={250} aria-label="Measurements">
      <Stack gap={4}>
        {!isTauri() && <Badge color="orange" variant="light" w="fit-content">Sample data, not from this PC</Badge>}
        {rows.map(([k, v]) => (
          <Group key={k} justify="space-between" wrap="nowrap">
            <Text size="sm" c="dimmed">{k}</Text>
            <Text size="sm" ff="monospace">{v}</Text>
          </Group>
        ))}
      </Stack>
    </Paper>
  )
}
