import { Badge, Group, List, Paper, SimpleGrid, Stack, Text, Title } from "@mantine/core"
import { Reveal } from "@/components/Reveal"
import { StateNote } from "@/components/StateNote"
import type { DeviceInventory as Inventory } from "@/lib/deviceInventory"

/**
 * The parts of this PC by model name, one card per kind. A list Windows would not give up says so in words and
 * never reads as "none": not checked is not the same as nothing there. Names only, and the footer says so.
 */
export function DeviceInventory({ inventory, sample, order = 2 }: { inventory: Inventory; sample?: boolean; order?: 2 | 3 }) {
  return (
    <Stack gap="xs">
      <Group justify="space-between" align="baseline" px="md">
        <Title order={order}>Parts of this PC</Title>
        {sample && <Badge color="orange" variant="light">Sample data, not from this PC</Badge>}
      </Group>
      {!inventory.checked ? (
        <Paper withBorder p="md"><StateNote kind="empty">Lathe could not read the list of parts this time. That does not mean there are none.</StateNote></Paper>
      ) : (
        <SimpleGrid cols={{ base: 1, md: 2 }} spacing="sm">
          {inventory.groups.map((g, i) => (
            <Reveal key={g.key} index={i}>
              <Paper withBorder p="md" h="100%">
                <Stack gap={6}>
                  <Group justify="space-between" align="baseline">
                    <Title order={3} size="h5">{g.label}</Title>
                    {g.checked && g.names.length > 0 && <Text size="sm" c="dimmed">{g.names.length}</Text>}
                  </Group>
                  {!g.checked ? (
                    <StateNote kind="empty">Windows did not let Lathe read this list. That is not the same as none.</StateNote>
                  ) : g.names.length === 0 ? (
                    <StateNote kind="empty">None found.</StateNote>
                  ) : (
                    <List listStyleType="none" spacing={2} aria-label={g.label}>
                      {g.names.map((n) => <List.Item key={n}><Text size="sm">{n}</Text></List.Item>)}
                    </List>
                  )}
                </Stack>
              </Paper>
            </Reveal>
          ))}
        </SimpleGrid>
      )}
      <Text size="sm" c="dimmed" px="md">Model names only. Lathe does not read or show serial numbers, MAC addresses or IP addresses, and nothing here leaves this PC.</Text>
    </Stack>
  )
}
