import { useEffect, useState } from "react"
import { Button, Code, Group, Modal, ScrollArea, SegmentedControl, Stack, Text } from "@mantine/core"

export type ReportFormat = "md" | "html"

interface Props {
  opened: boolean
  onClose: () => void
  /** The redacted report in this format, as the app builds it. Nothing is sent anywhere. */
  getText: (format: ReportFormat) => Promise<string>
  /** Saves the report into Downloads and returns where. */
  onSave: (format: ReportFormat) => Promise<string>
}

/** The scan report as text to read first, then copy or save. It is built without names or addresses, and goes nowhere by itself. */
export function ReportDialog({ opened, onClose, getText, onSave }: Props) {
  const [format, setFormat] = useState<ReportFormat>("md")
  const [text, setText] = useState("")
  const [error, setError] = useState<string | null>(null)
  const [note, setNote] = useState<string | null>(null)
  useEffect(() => {
    if (!opened) return
    let alive = true
    setText(""); setError(null); setNote(null)
    getText(format).then((t) => { if (alive) setText(t) }).catch((e) => { if (alive) setError(e instanceof Error ? e.message : String(e)) })
    return () => { alive = false }
  }, [opened, format, getText])
  const copy = async () => {
    setNote(null)
    try { await navigator.clipboard.writeText(text); setNote("Copied.") } catch { setError("Your PC would not let Lathe copy. Save it instead.") }
  }
  const save = async () => {
    setError(null); setNote(null)
    try { setNote(`Saved to ${await onSave(format)}`) } catch (e) { setError(e instanceof Error ? e.message : String(e)) }
  }
  return (
    <Modal opened={opened} onClose={onClose} title={<Text fw={600}>Your scan report</Text>} size="lg">
      <Stack gap="md">
        <Text size="sm" c="dimmed">This is exactly what gets copied or saved. Your name, the PC's name, Wi-Fi names, addresses and serial numbers are left out. Lathe does not send it anywhere.</Text>
        <SegmentedControl value={format} onChange={(v) => setFormat(v as ReportFormat)} data={[{ value: "md", label: "Markdown" }, { value: "html", label: "HTML" }]} aria-label="Report format" />
        <ScrollArea.Autosize mah={320}><Code block aria-label="Report text">{text || (error ? "" : "Building the report…")}</Code></ScrollArea.Autosize>
        {error && <Text size="sm" c="red" role="alert">{error}</Text>}
        {note && <Text size="sm" role="status">{note}</Text>}
        <Group justify="flex-end" gap="sm">
          <Button variant="default" onClick={copy} disabled={!text}>Copy</Button>
          <Button onClick={save} disabled={!text}>Save to Downloads</Button>
        </Group>
      </Stack>
    </Modal>
  )
}
