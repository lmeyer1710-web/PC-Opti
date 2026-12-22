import { Button, Group, Loader, Progress, Stack, Text } from "@mantine/core"
import { Reveal } from "@/components/Reveal"
import { useMotion } from "@/lib/motion"

interface Props { steps: string[]; current: number; waiting?: string; onCancel: () => void }

/** The scan's steps with live status, one thin progress bar, and Cancel. */
export function ScanProgress({ steps, current, waiting, onCancel }: Props) {
  const motion = useMotion()
  const status = (i: number, label: string) => (i < current ? "Done" : i === current ? (waiting === label ? "Waiting for you" : "Working on it") : "")
  return (
    <Stack gap="md" maw={720}>
      <Progress value={((current + 0.5) / steps.length) * 100} size="sm" aria-label="Scan progress" />
      <Stack gap={0} aria-live="polite">
        {steps.map((label, i) => (
          <Group key={label} justify="space-between" py="sm">
            <Text size="sm" c={i <= current ? undefined : "dimmed"}>{label}</Text>
            <Group gap="xs">
              {motion && i === current && waiting !== label && <Loader type="dots" size="xs" aria-hidden />}
              {i < current
                ? <Reveal transition="pop" duration={260}><Text size="sm" c="dimmed">Done</Text></Reveal>
                : <Text size="sm" c="dimmed">{status(i, label)}</Text>}
            </Group>
          </Group>
        ))}
      </Stack>
      <Group><Button variant="default" onClick={onCancel}>Cancel</Button></Group>
    </Stack>
  )
}
