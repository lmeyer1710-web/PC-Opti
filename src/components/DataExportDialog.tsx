import { useEffect, useState } from "react"
import { Button, Code, Group, Modal, ScrollArea, SegmentedControl, Stack, Text, TextInput } from "@mantine/core"

export type ExportFormat = "json" | "csv"

interface Props {
  opened: boolean
  onClose: () => void
  /** Your history and the last scan's findings in this format, names and addresses removed. Built on this PC; nothing is sent. */
  getText: (format: ExportFormat) => Promise<string>
  /** Writes the export to a file at this full path and returns where. It never replaces a file that exists. */
  onSave: (format: ExportFormat, path: string) => Promise<string>
}

/** Export your own data: read it first, then copy it or write it to a file you name. It goes nowhere by itself. */
export function DataExportDialog({ opened, onClose, getText, onSave }: Props) {
  const [format, setFormat] = useState<ExportFormat>("json")
  const [text, setText] = useState("")
  const [path, setPath] = useState("")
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
    setError(null); setNote(null)
    try { await navigator.clipboard.writeText(text); setNote("Copied.") } catch { setError("Your PC would not let Lathe copy. Save it to a file instead.") }
  }
  const save = async () => {
    setError(null); setNote(null)
    try { setNote(`Saved to ${await onSave(format, path.trim())}`) } catch (e) { setError(e instanceof Error ? e.message : String(e)) }
  }
  return (
    <Modal opened={opened} onClose={onClose} title={<Text fw={600}>Export your data</Text>} size="lg">
      <Stack gap="md">
        <Text size="sm" c="dimmed">This is your scan history and the last scan's findings, exactly as it would be saved. Your name, the PC's name, Wi-Fi names, addresses and serial numbers are left out. Lathe does not send it anywhere.</Text>
        <SegmentedControl value={format} onChange={(v) => setFormat(v as ExportFormat)} data={[{ value: "json", label: "JSON" }, { value: "csv", label: "CSV" }]} aria-label="Export format" />
        <ScrollArea.Autosize mah={280}><Code block aria-label="Export text">{text || (error ? "" : "Building the export…")}</Code></ScrollArea.Autosize>
        <TextInput label="Save to this file" description={`A full path on this PC ending in .${format}. A file that already exists is never replaced.`} placeholder={`C:\\Users\\you\\Documents\\lathe-data.${format}`} value={path} onChange={(e) => setPath(e.currentTarget.value)} />
        {error && <Text size="sm" c="red" role="alert">{error}</Text>}
        {note && <Text size="sm" role="status">{note}</Text>}
        <Group justify="flex-end" gap="sm">
          <Button variant="default" onClick={copy} disabled={!text}>Copy</Button>
          <Button onClick={save} disabled={!text || !path.trim()}>Save to file</Button>
        </Group>
      </Stack>
    </Modal>
  )
}
