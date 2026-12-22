import { Badge, Stack, Table, Text } from "@mantine/core"
import { Reveal } from "@/components/Reveal"
import { when } from "@/lib/format"
import { kindName, type TimelineEvent } from "@/lib/history"

interface Props {
  events: TimelineEvent[]
  /** Tweak id to its plain name, for Lathe's own changes. */
  names?: Record<string, string>
}

/** What happened to this PC, newest first. A row found by comparing two scans says so, because the exact moment is not known. */
export function ChangeTimeline({ events, names = {} }: Props) {
  if (!events.length) return <Text size="sm" c="dimmed">Nothing recorded yet. Changes show up here after your next health check.</Text>
  return (
    <Table layout="fixed">
      <Table.Thead>
        <Table.Tr>
          <Table.Th w="17%">When</Table.Th>
          <Table.Th w="18%">What</Table.Th>
          <Table.Th>Details</Table.Th>
        </Table.Tr>
      </Table.Thead>
      <Table.Tbody>
        {events.map((e, i) => {
          const name = e.tweakId ? names[e.tweakId] : undefined
          return (
            <Reveal key={`${e.at}-${e.kind}-${i}`} index={i}>{(st) => (
              <Table.Tr style={st}>
                <Table.Td c="dimmed">{e.approximate ? "Around " : ""}{when(e.at)}</Table.Td>
                <Table.Td><Badge variant="default">{kindName[e.kind]}</Badge></Table.Td>
                <Table.Td>
                  <Stack gap={0}>
                    <Text size="sm">{name ? `${e.kind === "our-revert" ? "Put back" : "Changed"}: ${name}` : e.title}</Text>
                    <Text size="sm" c="dimmed">{e.detail}</Text>
                    {e.approximate && <Text size="xs" c="dimmed">Found between two scans, so the exact time is not known.</Text>}
                  </Stack>
                </Table.Td>
              </Table.Tr>
            )}</Reveal>
          )
        })}
      </Table.Tbody>
    </Table>
  )
}
