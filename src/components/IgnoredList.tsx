import { Alert, Button, Group, Stack, Table, Text, Title } from "@mantine/core"
import type { IgnoredFinding, ReappearedFinding } from "@/lib/scan"

interface Props {
  ignored: IgnoredFinding[]
  reappeared?: ReappearedFinding[]
  onUnignore: (id: string) => void
}

/** What the person chose to ignore, listed with the reason and never hidden, and the ignored ones that are back. */
export function IgnoredList({ ignored, reappeared = [], onUnignore }: Props) {
  if (!ignored.length && !reappeared.length) return null
  return (
    <Stack gap="xs">
      {reappeared.length > 0 && (
        <Alert variant="light" color="yellow" title="An ignored finding is back">
          <Stack gap={4}>{reappeared.map((r) => <Text key={r.id} size="sm">{r.why}</Text>)}</Stack>
        </Alert>
      )}
      {ignored.length > 0 && (
        <>
          <Group justify="space-between" align="baseline" px="md"><Title order={2}>Ignored by you</Title><Text size="sm" c="dimmed">Listed, never hidden</Text></Group>
          <Table layout="fixed">
            <Table.Tbody>
              {ignored.map((i) => (
                <Table.Tr key={i.id}>
                  <Table.Td>
                    <Text size="sm" fw={500}>{i.title}</Text>
                    <Text size="sm" c="dimmed">{i.reason}. Ignored on {i.ignoredOn}{i.revisitOn ? `; Lathe asks again on ${i.revisitOn}` : ""}.</Text>
                  </Table.Td>
                  <Table.Td w={150} ta="right"><Button size="xs" variant="default" onClick={() => onUnignore(i.id)} aria-label={`Stop ignoring: ${i.title}`}>Stop ignoring</Button></Table.Td>
                </Table.Tr>
              ))}
            </Table.Tbody>
          </Table>
        </>
      )}
    </Stack>
  )
}
