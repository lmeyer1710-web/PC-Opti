import { Alert } from "@mantine/core"

/** Shown in the desktop app, where the full scan reads and reports but changes nothing yet. */
export function PreviewNotice() {
  return <Alert color="lathe" variant="light">Preview. This scan only reads your PC and reports what it finds. It doesn't change anything yet.</Alert>
}
