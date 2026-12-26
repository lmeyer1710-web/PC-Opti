import { useState } from "react"
import { Accordion, Badge, Button, Group, Stack, Table, Text, Title } from "@mantine/core"
import { StateNote } from "@/components/StateNote"
import { when } from "@/lib/format"
import { tweakLabel, type TweakChange } from "@/lib/tweakHistory"

const STATE: Record<TweakChange["undone"], string> = { none: "", some: "Partly put back", all: "Put back" }

/**
 * What Lathe changed, one row per action, newest first. Open a row to see each value: what it was, what it is now.
 * Undo is the only button and is never the filled one; it puts back every value of that change not yet put back.
 */
export function TweakHistory({ changes, onUndo, name = tweakLabel, order = 2 }: {
  changes: TweakChange[]
  /** Called with the undo record ids of the values still to put back. */
  onUndo?: (undoRecords: string[]) => void
  name?: (tweakId: string) => string
  order?: 2 | 3
}) {
  // Rows start closed, and a closed row's content is not rendered, so no button is focusable while hidden.
  const [open, setOpen] = useState<string[]>([])
  return (
    <Stack gap="xs">
      <Group justify="space-between" align="baseline" px="md">
        <Title order={order}>What Lathe changed</Title>
        <Text size="sm" c="dimmed">Newest first</Text>
      </Group>
      {changes.length === 0 ? (
        <StateNote kind="empty">Lathe has not changed anything on this PC yet.</StateNote>
      ) : (
        <Accordion variant="separated" multiple value={open} onChange={setOpen}>
          {changes.map((c) => {
            const key = `${c.tweakId}-${c.time}`.replace(/[^A-Za-z0-9_-]+/g, "-")
            const left = c.values.filter((v) => !v.undone)
            return (
              <Accordion.Item key={key} value={key}>
                <Accordion.Control>
                  <Group gap="sm" wrap="nowrap">
                    <Text fw={600}>{name(c.tweakId)}</Text>
                    {c.kind === "startup" && <Badge variant="default">Startup</Badge>}
                    {c.undone !== "none" && <Badge variant="light">{STATE[c.undone]}</Badge>}
                    <Text size="sm" c="dimmed" ml="auto">{when(c.time)}</Text>
                  </Group>
                </Accordion.Control>
                <Accordion.Panel>{open.includes(key) && (<>
                  <Stack gap="sm">
                    <Table withRowBorders={false}>
                      <Table.Thead><Table.Tr><Table.Th>Changed</Table.Th><Table.Th>Was</Table.Th><Table.Th>Now</Table.Th></Table.Tr></Table.Thead>
                      <Table.Tbody>
                        {c.values.map((v) => (
                          <Table.Tr key={v.undoRecord}>
                            <Table.Td><Text size="sm" c={v.undone ? "dimmed" : undefined}>{v.target}</Text></Table.Td>
                            <Table.Td><Text size="sm" c="dimmed">{v.from}</Text></Table.Td>
                            <Table.Td><Text size="sm" c="dimmed">{v.undone ? `${v.to}, put back` : v.to}</Text></Table.Td>
                          </Table.Tr>
                        ))}
                      </Table.Tbody>
                    </Table>
                    {onUndo && left.length > 0 && (
                      <Group><Button variant="default" size="xs" onClick={() => onUndo(left.map((v) => v.undoRecord))}>{c.values.length > 1 ? "Put this change back" : "Put it back"}</Button></Group>
                    )}
                  </Stack>
                </>)}</Accordion.Panel>
              </Accordion.Item>
            )
          })}
        </Accordion>
      )}
    </Stack>
  )
}
