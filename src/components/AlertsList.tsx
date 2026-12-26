import { useState } from "react"
import { Anchor, Badge, Box, Button, Group, Menu, Stack, Table, Text, Title } from "@mantine/core"
import { RowAction } from "@/components/RowAction"
import { when } from "@/lib/format"
import { howLabel, severityLabel, SNOOZES, stamp, type AlertsView } from "@/lib/alerts"

interface Props {
  view: AlertsView
  onDismiss: (key: string) => void
  onSnooze: (key: string, hours: number) => void
  /** Browser sample data: labelled, never shown in the desktop app. */
  sample?: boolean
}

/** Alerts from real scan findings. Dismiss closes one, snooze hides it for a while, history shows what happened to past ones. */
export function AlertsList({ view, onDismiss, onSnooze, sample }: Props) {
  const [history, setHistory] = useState(false)
  return (
    <Stack gap="sm" maw={720}>
      <Group justify="space-between" align="baseline">
        <Title order={2}>Alerts{view.count > 0 ? ` (${view.count})` : ""}</Title>
        {sample && <Badge color="orange" variant="light">Sample data, not from this PC</Badge>}
      </Group>
      {view.alerts.length === 0 && <Text size="sm" c="dimmed">No alerts. One appears only when a scan finds a problem and can show what it read.</Text>}
      {view.alerts.map((a) => (
        <Group key={a.key} justify="space-between" wrap="nowrap" align="flex-start">
          <Group gap="sm" wrap="nowrap" align="flex-start">
            <Box role="img" mt={6} w={10} h={10} bdrs="50%" bg={a.severity === "problem" ? "red.6" : "orange.5"} aria-label={severityLabel(a.severity)} flex="0 0 auto" />
            <Stack gap={2}>
              <Text size="sm" fw={500}>{a.title}</Text>
              <Text size="sm" c="dimmed">{a.text}</Text>
              <Text size="xs" c="dimmed">First seen {when(stamp(a.firstSeen))}</Text>
            </Stack>
          </Group>
          <Group gap="xs" wrap="nowrap">
            <Menu position="bottom-end">
              <Menu.Target><Button size="xs" variant="default" aria-label={`Snooze: ${a.title}`}>Snooze</Button></Menu.Target>
              <Menu.Dropdown>{SNOOZES.map((s) => <Menu.Item key={s.hours} onClick={() => onSnooze(a.key, s.hours)}>{s.label}</Menu.Item>)}</Menu.Dropdown>
            </Menu>
            <RowAction aria-label={`Dismiss: ${a.title}`} onClick={() => onDismiss(a.key)}>Dismiss</RowAction>
          </Group>
        </Group>
      ))}
      <Text size="xs" c="dimmed">Alerts wait in this list. Lathe does not pop one up while a game is running.</Text>
      {view.history.length > 0 && (
        <>
          <Anchor size="sm" component="button" w="fit-content" aria-expanded={history} onClick={() => setHistory((h) => !h)}>History ({view.history.length})</Anchor>
          {history && (
            <Table layout="fixed" highlightOnHover={false}>
              <Table.Tbody>
                {view.history.map((p, i) => (
                  <Table.Tr key={`${p.alert.key}-${i}`}>
                    <Table.Td><Text size="sm">{p.alert.title}</Text></Table.Td>
                    <Table.Td w={260}><Text size="sm" c="dimmed">{howLabel(p.how)}, {when(stamp(p.at))}</Text></Table.Td>
                  </Table.Tr>
                ))}
              </Table.Tbody>
            </Table>
          )}
        </>
      )}
    </Stack>
  )
}
