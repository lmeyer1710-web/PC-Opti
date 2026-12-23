import { useState } from "react"
import { Button, Group, Stack, Text, TextInput } from "@mantine/core"

export const MAX_REASON = 200

interface Props {
  title: string
  /** Throws a plain sentence when the app refuses (a reason that is empty or too long, a date in the past). */
  onIgnore: (reason: string, revisitOn: string | null) => Promise<void>
}

/** Inside an open finding: ignore it with a reason (required) and, if wanted, a day to look again. */
export function IgnoreForm({ title, onIgnore }: Props) {
  const [open, setOpen] = useState(false)
  const [reason, setReason] = useState("")
  const [date, setDate] = useState("")
  const [error, setError] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)
  if (!open) return <Group><Button size="xs" variant="subtle" onClick={() => setOpen(true)} aria-label={`Ignore: ${title}`}>Ignore this finding</Button></Group>
  const submit = async () => {
    setError(null); setBusy(true)
    try { await onIgnore(reason, date || null) } catch (e) { setError(e instanceof Error ? e.message : String(e)) } finally { setBusy(false) }
  }
  return (
    <Stack gap="xs" maw={520}>
      <Text size="sm" c="dimmed">It stays listed under "Ignored by you" with your reason. Lathe never fixes an ignored finding, and tells you if it comes back worse.</Text>
      <TextInput label="Why are you ignoring it?" description="A few words, so you can find out later." value={reason} maxLength={MAX_REASON} onChange={(e) => setReason(e.currentTarget.value)} />
      <TextInput label="Look at it again on (optional)" type="date" value={date} onChange={(e) => setDate(e.currentTarget.value)} />
      {error && <Text size="sm" c="red" role="alert">{error}</Text>}
      <Group gap="sm">
        <Button size="xs" variant="default" loading={busy} onClick={submit} aria-label={`Confirm ignore: ${title}`}>Ignore</Button>
        <Button size="xs" variant="subtle" onClick={() => setOpen(false)}>Cancel</Button>
      </Group>
    </Stack>
  )
}
