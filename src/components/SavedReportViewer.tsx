import { useState } from "react"
import { Alert, Button, Code, FileButton, ScrollArea, Stack, Text, Title } from "@mantine/core"
import { check } from "@/lib/savedReport"
import { S } from "@/lib/strings"

/**
 * Opens a report file Lathe wrote earlier (your own, or one a friend sent) and shows it as plain text. It is kept apart
 * from this PC's live results: nothing here comes from a scan of this PC, and the text is read in this window only,
 * never saved or sent.
 */
export function SavedReportViewer() {
  const [shown, setShown] = useState<string | null>(null)
  const [problem, setProblem] = useState<string | null>(null)

  const pick = async (file: File | null) => {
    setProblem(null)
    if (!file) return
    const text = file.size > 1024 * 1024 ? "" : await file.text()
    const r = check(file.name, file.size, text)
    if (r.ok) setShown(r.text)
    else { setShown(null); setProblem(r.reason) }
  }

  return (
    <Stack gap="xs">
      <Title order={2}>{S.savedReportViewer.openASavedReport}</Title>
      <Text size="sm">{S.savedReportViewer.readAReportFile}</Text>
      {shown === null && (
        <FileButton onChange={(f) => void pick(f)} accept=".txt,.md,text/plain,text/markdown">
          {(props) => <Button {...props} size="xs" variant="default" w="fit-content" aria-label={S.savedReportViewer.chooseASavedReport}>{S.savedReportViewer.chooseAReportFile}</Button>}
        </FileButton>
      )}
      {problem && <Text size="sm" role="alert">{problem}</Text>}
      {shown !== null && (
        <Stack gap="xs">
          <Alert variant="light" color="gray" title={S.savedReportViewer.viewingASavedReport}>
            <Text size="sm">{S.savedReportViewer.nothingBelowComesFrom}</Text>
          </Alert>
          <ScrollArea.Autosize mah={420}>
            <Code block fz="xs">{shown}</Code>
          </ScrollArea.Autosize>
          <Button size="xs" variant="default" w="fit-content" onClick={() => setShown(null)}>{S.savedReportViewer.closeTheReport}</Button>
        </Stack>
      )}
    </Stack>
  )
}
