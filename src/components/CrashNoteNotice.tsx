import { useEffect, useState } from "react"
import { Alert, Button, Group, ScrollArea, Stack, Text } from "@mantine/core"
import { api } from "@/lib/api"

interface Props {
  /** Given in stories and tests. When left out the notice asks the app itself (nothing is shown in the browser). */
  note?: string | null
}

/**
 * Shown at the next start after Lathe itself stopped. It offers the cleaned note and says nothing was sent. The two
 * buttons are equal: opening the note and putting it away are both fine, and neither sends anything.
 */
export function CrashNoteNotice({ note }: Props) {
  const [read, setRead] = useState<string | null>(null)
  const [open, setOpen] = useState(false)
  const [gone, setGone] = useState(false)
  useEffect(() => {
    if (note !== undefined) return
    let alive = true
    api.crashNotePending().then((t) => { if (alive) setRead(t) }).catch(() => {})
    return () => { alive = false }
  }, [note])
  const text = note === undefined ? read : note
  if (!text || gone) return null
  const putAway = () => { void api.crashNoteDismiss().catch(() => {}); setGone(true) }
  return (
    <Alert variant="light" color="yellow" title="Lathe stopped by itself last time">
      <Stack gap="xs">
        <Text size="sm">Lathe left a short note about it on this PC. Nothing was sent anywhere. Names and folders were removed, but read it before you share it.</Text>
        {open && (
          <ScrollArea.Autosize mah={200}>
            <Text size="xs" ff="monospace" style={{ whiteSpace: "pre-wrap" }}>{text}</Text>
          </ScrollArea.Autosize>
        )}
        <Group gap="xs">
          <Button size="xs" variant="default" onClick={() => setOpen((o) => !o)}>{open ? "Hide the note" : "Read the note"}</Button>
          <Button size="xs" variant="default" onClick={putAway}>Put the note away</Button>
        </Group>
      </Stack>
    </Alert>
  )
}
