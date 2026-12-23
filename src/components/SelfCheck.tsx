import { useEffect, useState } from "react"
import { Badge, Stack, Table, Text, Title } from "@mantine/core"
import { api, isTauri } from "@/lib/api"
import type { SelfCheckRow } from "@/lib/selfCheck"

/** A plain list of facts about Lathe itself. It never scores anything and never offers a change. */
export function SelfCheck() {
  const [rows, setRows] = useState<SelfCheckRow[] | null>(null)
  const [failed, setFailed] = useState(false)
  useEffect(() => { api.getSelfCheck().then(setRows, () => setFailed(true)) }, [])
  return (
    <Stack gap="xs">
      <Title order={2}>About Lathe</Title>
      {!isTauri() && <Badge color="orange" variant="light" w="fit-content">Sample data, not from this PC</Badge>}
      {failed && <Text size="sm" c="dimmed">Not available: Lathe could not read its own details.</Text>}
      {!failed && !rows && <Text size="sm" c="dimmed">Reading...</Text>}
      {rows && (
        <Table aria-label="About Lathe" layout="fixed" highlightOnHover={false}>
          <Table.Tbody>
            {rows.map((r) => (
              <Table.Tr key={r.id}>
                <Table.Th w="30%" fw={500}>{r.label}</Table.Th>
                <Table.Td>{r.value}</Table.Td>
              </Table.Tr>
            ))}
          </Table.Tbody>
        </Table>
      )}
    </Stack>
  )
}
