import { Table, Text, Tooltip } from "@mantine/core"
import type { Change } from "@/lib/api"

/** Long registry paths shrink to their last two parts; the full path is on hover. */
export const shortTarget = (t: string) => {
  const parts = t.split("\\")
  return parts.length > 3 ? `…\\${parts.slice(-2).join("\\")}` : t
}

export const kindLabel: Record<Change["kind"], string> = { registry: "Registry", service: "Service", powercfg: "Power plan", nvidia: "NVIDIA", setting: "Setting", startup: "Startup item" }

/** The exact settings an action will touch: where, what, now, after. */
export function ChangeList({ changes }: { changes: Change[] }) {
  return (
    <Table verticalSpacing="xs" highlightOnHover={false} layout="fixed">
      <Table.Thead>
        <Table.Tr>
          <Table.Th w={96}>Area</Table.Th>
          <Table.Th>Setting</Table.Th>
          <Table.Th w={130}>Now</Table.Th>
          <Table.Th w={130}>After</Table.Th>
        </Table.Tr>
      </Table.Thead>
      <Table.Tbody>
        {changes.map((c, i) => (
          <Table.Tr key={i}>
            <Table.Td c="dimmed">{kindLabel[c.kind]}</Table.Td>
            <Table.Td>
              <Tooltip label={c.target} disabled={shortTarget(c.target) === c.target}>
                <Text size="sm" truncate="end">{shortTarget(c.target)}</Text>
              </Tooltip>
            </Table.Td>
            <Table.Td c="dimmed">{c.from}</Table.Td>
            <Table.Td c="lathe">{c.to}</Table.Td>
          </Table.Tr>
        ))}
      </Table.Tbody>
    </Table>
  )
}
