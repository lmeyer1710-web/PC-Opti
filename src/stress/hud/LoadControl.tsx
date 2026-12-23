import { Paper, SegmentedControl, Slider, Stack, Switch, Text } from "@mantine/core"
import { MAX_LEVEL } from "../load"
import { BANDS, bandOf } from "./levels"

interface Props { level: number; auto: boolean; onLevel: (n: number) => void; onAuto: (b: boolean) => void }

export function LoadControl({ level, auto, onLevel, onAuto }: Props) {
  const band = bandOf(level)
  return (
    <Paper withBorder p="sm" w={320} aria-label="Load">
      <Stack gap="xs">
        <Text size="sm" fw={600}>Load</Text>
        <SegmentedControl
          fullWidth
          size="xs"
          aria-label="Load level"
          value={band.value}
          onChange={(v) => onLevel(BANDS.find((b) => b.value === v)!.level)}
          data={BANDS.map((b) => ({ value: b.value, label: b.label }))}
        />
        <Slider min={1} max={MAX_LEVEL} step={1} value={level} onChange={onLevel} label={(v) => `Level ${v}`} aria-label="Fine load level" />
        <Text size="xs" c="dimmed">{band.detail}</Text>
        {level >= MAX_LEVEL - 4 && <Text size="xs" c="yellow">This pushes the GPU hard and the fans will spin up. Lower it if it gets too hot.</Text>}
        <Switch size="sm" label="Raise the load by itself" description="Lathe steps it up while the frame rate holds, and back down when it drops." checked={auto} onChange={(e) => onAuto(e.currentTarget.checked)} />
      </Stack>
    </Paper>
  )
}
