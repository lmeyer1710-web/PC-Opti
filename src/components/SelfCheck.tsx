import { useEffect, useState } from "react"
import { Badge, Stack, Table, Text, Title } from "@mantine/core"
import { api, isTauri } from "@/lib/api"
import type { SelfCheckRow } from "@/lib/selfCheck"
import { S } from "@/lib/strings"

/** A plain list of facts about Lathe itself. It never scores anything and never offers a change. */
export function SelfCheck() {
  const [rows, setRows] = useState<SelfCheckRow[] | null>(null)
  const [failed, setFailed] = useState(false)
  useEffect(() => { api.getSelfCheck().then(setRows, () => setFailed(true)) }, [])
  return (
    <Stack gap="xs">
      <Title order={2}>{S.selfCheck.aboutLathe}</Title>
      {!isTauri() && <Badge color="orange" variant="light" w="fit-content">{S.selfCheck.sampleDataNotFrom}</Badge>}
      {failed && <Text size="sm" c="dimmed">{S.selfCheck.notAvailableLatheCould}</Text>}
      {!failed && !rows && <Text size="sm" c="dimmed">{S.selfCheck.reading}</Text>}
      {rows && (
        <Table aria-label={S.selfCheck.aboutLathe} layout="fixed" highlightOnHover={false}>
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
