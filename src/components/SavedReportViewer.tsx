import { useRef, useState } from "react"
import { Alert, Button, ScrollArea, Stack, Text, Title } from "@mantine/core"
import { check } from "@/lib/savedReport"

/**
 * Opens a report file Lathe wrote earlier (your own, or one a friend sent) and shows it as plain text. It is kept apart
 * from this PC's live results: nothing here comes from a scan of this PC, and the text is read in this window only,
 * never saved or sent.
 */
export function SavedReportViewer() {
  const input = useRef<HTMLInputElement>(null)
  const [shown, setShown] = useState<string | null>(null)
  const [problem, setProblem] = useState<string | null>(null)

  const pick = async (file: File | undefined) => {
    setProblem(null)
    if (!file) return
    const text = file.size > 1024 * 1024 ? "" : await file.text()
    const r = check(file.name, file.size, text)
    if (r.ok) setShown(r.text)
    else { setShown(null); setProblem(r.reason) }
    if (input.current) input.current.value = ""
  }

  return (
    <Stack gap="xs">
      <Title order={2}>Open a saved report</Title>
      <Text size="sm">Read a report file Lathe made earlier, yours or one a friend sent. It is shown here as plain text and is not mixed with this PC's results.</Text>
      <input ref={input} type="file" accept=".txt,.md,text/plain,text/markdown" aria-label="Choose a saved report" hidden onChange={(e) => void pick(e.currentTarget.files?.[0])} />
      {shown === null && <Button size="xs" variant="default" w="fit-content" onClick={() => input.current?.click()}>Choose a report file</Button>}
      {problem && <Text size="sm" role="alert">{problem}</Text>}
      {shown !== null && (
        <Stack gap="xs">
          <Alert variant="light" color="gray" title="Viewing a saved report, not this PC">
            <Text size="sm">Nothing below comes from a scan of this PC. It was read from the file you chose and is not saved or sent.</Text>
          </Alert>
          <ScrollArea.Autosize mah={420}>
            <Text size="xs" ff="monospace" style={{ whiteSpace: "pre-wrap" }}>{shown}</Text>
          </ScrollArea.Autosize>
          <Button size="xs" variant="default" w="fit-content" onClick={() => setShown(null)}>Close the report</Button>
        </Stack>
      )}
    </Stack>
  )
}
