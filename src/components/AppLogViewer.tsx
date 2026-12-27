import { useCallback, useEffect, useState } from "react"
import { Button, Group, ScrollArea, SegmentedControl, Stack, Text, Title } from "@mantine/core"
import { api, type LogLevel, type LogLine } from "@/lib/api"
import { S } from "@/lib/strings"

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
      <Title order={2}>{S.appLogViewer.latheSOwnLog}</Title>
      <Text size="sm">{S.appLogViewer.whatLatheItselfDid}</Text>
      <Group gap="md">
        <SegmentedControl size="xs" aria-label={S.appLogViewer.show} data={LEVELS} value={level} onChange={(v) => setLevel(v as LogLevel)} />
        <SegmentedControl size="xs" aria-label={S.appLogViewer.time} data={SPANS} value={span} onChange={setSpan} />
      </Group>
      {lines !== null && lines.length === 0 && <Text size="sm">{S.appLogViewer.nothingLoggedForThis}</Text>}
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
        <Button size="xs" variant="default" onClick={() => void copy()}>{S.appLogViewer.copyTheseLines}</Button>
        <Button size="xs" variant="default" onClick={openFolder}>{S.appLogViewer.openTheFolder}</Button>
      </Group>
      {note && <Text size="xs" role="status">{note}</Text>}
    </Stack>
  )
}
