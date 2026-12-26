import { useCallback, useEffect, useState } from "react"
import { Button, Group, ScrollArea, SegmentedControl, Stack, Text, Title } from "@mantine/core"
import { api, type LogLevel, type LogLine } from "@/lib/api"

const LEVELS = [
  { value: "info", label: "Everything" },
  { value: "warn", label: "Warnings and errors" },
  { value: "error", label: "Errors only" },
]
const SPANS = [
  { value: "1", label: "Last hour" },
  { value: "24", label: "Last day" },
  { value: "all", label: "All" },
]

/** Lathe's own log: what Lathe itself did. Already cleaned of names and addresses when written; it stays on this PC. */
export function AppLogViewer() {
  const [level, setLevel] = useState<LogLevel>("warn")
  const [span, setSpan] = useState("24")
  const [lines, setLines] = useState<LogLine[] | null>(null)
  const [note, setNote] = useState("")
  const hours = span === "all" ? null : Number(span)

  const load = useCallback(() => { api.appLog(level, hours).then(setLines, () => setLines([])) }, [level, hours])
  useEffect(load, [load])

  const copy = async () => {
    try {
      await navigator.clipboard.writeText(await api.copyAppLog(level, hours))
      setNote("Copied. Names and addresses were already removed.")
    } catch { setNote("Could not copy. Select the text and copy it instead.") }
  }
  const openFolder = () => { api.openLogFolder().then(() => setNote(""), (e) => setNote(String(e))) }

  return (
    <Stack gap="xs">
      <Title order={2}>Lathe's own log</Title>
      <Text size="sm">What Lathe itself did and where it hit a problem. It stays on this PC and is never uploaded.</Text>
      <Group gap="md">
        <SegmentedControl size="xs" aria-label="Show" data={LEVELS} value={level} onChange={(v) => setLevel(v as LogLevel)} />
        <SegmentedControl size="xs" aria-label="Time" data={SPANS} value={span} onChange={setSpan} />
      </Group>
      {lines !== null && lines.length === 0 && <Text size="sm">Nothing logged for this choice.</Text>}
      {lines !== null && lines.length > 0 && (
        <ScrollArea.Autosize mah={300}>
          <Stack gap={2}>
            {lines.map((l, i) => (
              <Text key={i} size="xs" ff="monospace">{new Date(l.at * 1000).toLocaleString()} {l.level.toUpperCase()} {l.text}</Text>
            ))}
          </Stack>
        </ScrollArea.Autosize>
      )}
      <Group gap="xs">
        <Button size="xs" variant="default" onClick={() => void copy()}>Copy these lines</Button>
        <Button size="xs" variant="default" onClick={openFolder}>Open the folder</Button>
      </Group>
      {note && <Text size="xs" role="status">{note}</Text>}
    </Stack>
  )
}
