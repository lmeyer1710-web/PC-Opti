import { useState } from "react"
import { Button, Group, Stack, Text, Textarea } from "@mantine/core"

export const MAX_WRONG = 300

interface Props {
  title: string
  /** Throws a plain sentence when the app refuses (an empty reason, one too long, no scan to report on). */
  onReport: (reason: string) => Promise<void>
}

/** Inside an open finding: say it was wrong, and why. Kept on this PC only, so the rule can be fixed later. */
export function WrongForm({ title, onReport }: Props) {
  const [open, setOpen] = useState(false)
  const [reason, setReason] = useState("")
  const [error, setError] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)
  const [done, setDone] = useState(false)
  if (done) return <Text size="sm" role="status">Noted. It is listed under "What you reported", on this PC only.</Text>
  if (!open) return <Group><Button size="xs" variant="subtle" onClick={() => setOpen(true)} aria-label={`This was wrong: ${title}`}>This was wrong</Button></Group>
  const submit = async () => {
    setError(null); setBusy(true)
    try { await onReport(reason); setDone(true) } catch (e) { setError(e instanceof Error ? e.message : String(e)) } finally { setBusy(false) }
  }
  return (
    <Stack gap="xs" maw={520}>
      <Text size="sm" c="dimmed">Tell Lathe what is wrong with this finding. It is kept on this PC. Nothing is sent unless you choose to export it.</Text>
      <Textarea label="What was wrong?" description="For example: the setting is already how I want it." value={reason} maxLength={MAX_WRONG} autosize minRows={2} onChange={(e) => setReason(e.currentTarget.value)} />
      {error && <Text size="sm" c="red" role="alert">{error}</Text>}
      <Group gap="sm">
        <Button size="xs" variant="default" loading={busy} onClick={submit} aria-label={`Confirm: this was wrong: ${title}`}>Save</Button>
        <Button size="xs" variant="subtle" onClick={() => setOpen(false)}>Cancel</Button>
      </Group>
    </Stack>
  )
}
