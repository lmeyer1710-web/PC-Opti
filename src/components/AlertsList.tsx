import { useEffect, useState } from "react"
import { Badge, Button, Group, Menu, Stack, Table, Text } from "@mantine/core"
import { notifications } from "@mantine/notifications"
import { api, isTauri } from "@/lib/api"
import { SNOOZE_CHOICES, type AlertsView } from "@/lib/alerts"

/** What the last scan found that is worth a look. Each alert can be dismissed or snoozed; nothing here changes the PC. */
export function AlertsList({ onOpen }: { onOpen?: (source: string) => void }) {
  const [view, setView] = useState<AlertsView | null>(null)
  const [failed, setFailed] = useState(false)
  const fail = (title: string) => (e: unknown) => notifications.show({ color: "red", title, message: String(e) })

  useEffect(() => { api.getAlerts().then(setView).catch(() => setFailed(true)) }, [])

  if (failed) return <Text size="sm" c="dimmed">The alerts list could not be read.</Text>
  if (!view) return <Text size="sm" c="dimmed">Looking at your alerts</Text>
  const alerts = view.alerts ?? []
  const dismiss = (key: string) => api.dismissAlert(key).then(setView).catch(fail("Couldn't dismiss the alert"))
  const snooze = (key: string, hours: number) => api.snoozeAlert(key, hours).then(setView).catch(fail("Couldn't snooze the alert"))

  return (
    <Stack gap="xs">
      {!isTauri() && <Badge color="orange" variant="light" w="fit-content">Sample data, not from this PC</Badge>}
      {alerts.length === 0 ? (
        <Text size="sm" c="dimmed">Nothing from the last scan needs your attention. Alerts appear here after a scan finds something.</Text>
      ) : (
        <Table layout="fixed">
          <Table.Tbody>
            {alerts.map((a) => (
              <Table.Tr key={a.key}>
                <Table.Td>
                  <Text size="sm" fw={500}>{a.title}</Text>
                  <Text size="sm" c="dimmed">{a.text}</Text>
                </Table.Td>
                <Table.Td w={260} ta="right">
                  <Group gap="xs" justify="flex-end" wrap="nowrap">
                    {onOpen && <Button size="xs" variant="default" onClick={() => onOpen(a.source)} aria-label={`Look at: ${a.title}`}>Look</Button>}
                    <Menu>
                      <Menu.Target><Button size="xs" variant="default" aria-label={`Snooze: ${a.title}`}>Snooze</Button></Menu.Target>
                      <Menu.Dropdown>
                        {SNOOZE_CHOICES.map((c) => <Menu.Item key={c.hours} onClick={() => snooze(a.key, c.hours)}>{c.label}</Menu.Item>)}
                      </Menu.Dropdown>
                    </Menu>
                    <Button size="xs" variant="default" onClick={() => dismiss(a.key)} aria-label={`Dismiss: ${a.title}`}>Dismiss</Button>
                  </Group>
                </Table.Td>
              </Table.Tr>
            ))}
          </Table.Tbody>
        </Table>
      )}
    </Stack>
  )
}
