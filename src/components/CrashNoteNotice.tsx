import { useEffect, useState } from "react"
import { Alert, Button, Code, Group, ScrollArea, Stack, Text } from "@mantine/core"
import { api } from "@/lib/api"
import { S } from "@/lib/strings"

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
    <Alert variant="light" color="yellow" title={S.crashNoteNotice.latheStoppedByItself}>
      <Stack gap="xs">
        <Text size="sm">{S.crashNoteNotice.latheLeftAShort}</Text>
        {open && (
          <ScrollArea.Autosize mah={200}>
            <Code block fz="xs">{text}</Code>
          </ScrollArea.Autosize>
        )}
        <Group gap="xs">
          <Button size="xs" variant="default" onClick={() => setOpen((o) => !o)}>{open ? "Hide the note" : "Read the note"}</Button>
          <Button size="xs" variant="default" onClick={putAway}>{S.crashNoteNotice.putTheNoteAway}</Button>
        </Group>
      </Stack>
    </Alert>
  )
}
