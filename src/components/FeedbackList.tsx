import { useState } from "react"
import { Button, Code, Group, Stack, Table, Text, Title } from "@mantine/core"

export interface FeedbackEntry { rule: string; severity: string; at: string; reason: string; evidence: string[] }

interface Props {
  entries: FeedbackEntry[]
  onRemove: (index: number) => Promise<void>
  /** The export as redacted JSON text, for reading before it is copied. Nothing is sent. */
  getText: () => Promise<string>
}

/** What you told Lathe was wrong, with a Remove on each line, and the export to read and copy. Empty: nothing shown. */
export function FeedbackList({ entries, onRemove, getText }: Props) {
  const [text, setText] = useState<string | null>(null)
  const [note, setNote] = useState<string | null>(null)
  const [error, setError] = useState<string | null>(null)
  if (!entries.length) return null
  const guard = async (f: () => Promise<void>) => { setError(null); setNote(null); try { await f() } catch (e) { setError(e instanceof Error ? e.message : String(e)) } }
  return (
    <Stack gap="xs" maw={760}>
      <Title order={3} size="h4">What you reported</Title>
      <Text size="sm" c="dimmed">Findings you said were wrong. Kept on this PC only.</Text>
      <Table verticalSpacing={4} aria-label="What you reported">
        <Table.Tbody>
          {entries.map((e, i) => (
            <Table.Tr key={`${e.at}-${e.rule}-${i}`}>
              <Table.Td><Text size="sm">{e.reason}</Text><Text size="xs" c="dimmed">{e.rule} · {e.at}</Text></Table.Td>
              <Table.Td w={90}><Button size="xs" variant="subtle" aria-label={`Remove report: ${e.reason}`} onClick={() => guard(async () => { await onRemove(i); setText(null) })}>Remove</Button></Table.Td>
            </Table.Tr>
          ))}
        </Table.Tbody>
      </Table>
      <Group gap="sm">
        <Button size="xs" variant="default" onClick={() => guard(async () => setText(await getText()))}>Show as text</Button>
        {text !== null && <Button size="xs" variant="subtle" onClick={() => guard(async () => { await navigator.clipboard.writeText(text); setNote("Copied.") })}>Copy</Button>}
      </Group>
      {text !== null && <Code block aria-label="Reported findings as text">{text}</Code>}
      {error && <Text size="sm" c="red" role="alert">{error}</Text>}
      {note && <Text size="sm" role="status">{note}</Text>}
    </Stack>
  )
}
