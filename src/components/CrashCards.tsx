import { Badge, Group, Paper, Stack, Text, Title } from "@mantine/core"
import { Reveal } from "@/components/Reveal"
import { day } from "@/lib/format"
import type { CrashGroup } from "@/lib/crashes"

const span = (g: CrashGroup) => (g.count === 1 || day(g.first) === day(g.last) ? `${g.count === 1 ? "1 crash" : `${g.count} crashes`} on ${day(g.last)}` : `${g.count} crashes, ${day(g.first)} to ${day(g.last)}`)

/** Crashes grouped by program. These are leads, never a verdict: the wording stays hedged. */
export function CrashCards({ groups }: { groups: CrashGroup[] }) {
  if (!groups.length) return null
  return (
    <Stack gap="xs">
      <Group justify="space-between" align="baseline" px="md"><Title order={2}>Crashes</Title><Text size="sm" c="dimmed">Leads, not proof</Text></Group>
      <Stack gap="sm">
        {groups.map((g, i) => (
          <Reveal key={g.program} index={i}>
            <Paper withBorder p="md">
              <Stack gap={4}>
                <Group gap="sm"><Text fw={600}>{g.program}</Text>{g.isGame && <Badge variant="default">Game</Badge>}</Group>
                <Text size="sm">{span(g)}</Text>
                {g.moduleNote && <Text size="sm" c="dimmed">{g.moduleNote}</Text>}
                {g.exceptionNote && <Text size="sm" c="dimmed">{g.exceptionNote}</Text>}
                {g.driverResets > 0 && (
                  <Text size="sm" c="dimmed">
                    A graphics driver reset happened within two minutes of {g.count === 1 ? "it" : g.driverResets === g.count ? `all ${g.count} of them` : `${g.driverResets} of them`}. That points at the driver or the card, but it does not prove it.
                  </Text>
                )}
              </Stack>
            </Paper>
          </Reveal>
        ))}
      </Stack>
    </Stack>
  )
}
