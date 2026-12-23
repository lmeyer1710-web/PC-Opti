import { useState } from "react"
import { Badge, Group, SegmentedControl, Stack, Switch, Table, Text, TextInput, Tooltip } from "@mantine/core"
import { Lock } from "lucide-react"
import { isTauri } from "@/lib/api"
import type { StartupItem, StartupList } from "@/lib/startup"

type Filter = "all" | "running" | "off"

interface Props {
  list: StartupList
  /** Called when a Switch is flipped. The screen decides whether to ask first. */
  onToggle: (item: StartupItem, enabled: boolean) => void
  /** The id of a row whose change is under way. */
  busy?: string | null
}

export function StartupTable({ list, onToggle, busy }: Props) {
  const [filter, setFilter] = useState<Filter>("all")
  const [query, setQuery] = useState("")
  const q = query.trim().toLowerCase()
  const rows = list.items.filter((i) =>
    (filter === "all" || (filter === "off" ? i.state === "disabled" : i.state !== "disabled")) &&
    (!q || `${i.name} ${i.program} ${i.whereText}`.toLowerCase().includes(q)))
  return (
    <Stack gap="md">
      <Group justify="space-between">
        <Group gap="md">
          <SegmentedControl size="xs" aria-label="Show" value={filter} onChange={(v) => setFilter(v as Filter)}
            data={[{ value: "all", label: "All" }, { value: "running", label: "Starts with Windows" }, { value: "off", label: "Switched off" }]} />
          {!isTauri() && <Badge color="orange" variant="light">Sample data, not from this PC</Badge>}
        </Group>
        <TextInput size="xs" placeholder="Search by name" aria-label="Search startup programs" value={query} onChange={(e) => setQuery(e.currentTarget.value)} w={220} />
      </Group>
      <Table verticalSpacing="xs">
        <Table.Thead>
          <Table.Tr><Table.Th>Starts with Windows</Table.Th><Table.Th>Name</Table.Th><Table.Th>Where</Table.Th><Table.Th>Startup impact</Table.Th></Table.Tr>
        </Table.Thead>
        <Table.Tbody>
          {rows.map((i) => (
            <Table.Tr key={i.id}>
              <Table.Td w={150}>
                {i.protected ? (
                  <Tooltip label="Needed by Windows"><Group gap={6} wrap="nowrap" aria-label={`${i.name} is needed by Windows`}><Lock size={14} /><Text size="sm" c="dimmed">Always on</Text></Group></Tooltip>
                ) : (
                  <Switch aria-label={`${i.name} starts with Windows`} checked={i.state !== "disabled"} disabled={busy === i.id || i.state === "unknown"} onChange={(e) => onToggle(i, e.currentTarget.checked)} />
                )}
              </Table.Td>
              <Table.Td>
                <Text size="sm">{i.name}</Text>
                {i.program && <Text size="xs" c="dimmed" lineClamp={1} title={i.program}>{i.program}</Text>}
              </Table.Td>
              <Table.Td><Text size="sm">{i.whereText}</Text>{i.needsAdmin && <Text size="xs" c="dimmed">Changing it needs administrator rights</Text>}</Table.Td>
              <Table.Td><Text size="sm" c="dimmed">{i.impact ?? "Not measured"}</Text></Table.Td>
            </Table.Tr>
          ))}
        </Table.Tbody>
      </Table>
      {rows.length === 0 && <Text size="sm" c="dimmed">{list.items.length === 0 ? "Nothing starts with Windows from the places Lathe can read." : "Nothing matches."}</Text>}
    </Stack>
  )
}
