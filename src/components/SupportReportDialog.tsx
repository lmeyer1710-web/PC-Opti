import { Button, Group, Modal, Stack, Text, Textarea } from "@mantine/core"

interface Props {
  opened: boolean
  text: string
  onClose: () => void
  onCopy: () => void
  onSave: () => void
}

/** Shows the redacted report before anything leaves the app. Nothing is sent: the person copies it and shares it themselves. */
export function SupportReportDialog({ opened, text, onClose, onCopy, onSave }: Props) {
  return (
    <Modal opened={opened} onClose={onClose} size="lg" title={<Text fw={600}>Support report</Text>}>
      <Stack gap="md">
        <Text size="sm" c="dimmed">
          Read it before you share it. Lathe removes user names, email addresses, IP addresses and MAC addresses, but it can miss things, so look it over. Lathe sends nothing: you copy it and give it to whoever is helping you.
        </Text>
        <Textarea aria-label="Support report text" readOnly autosize minRows={10} maxRows={18} value={text} styles={{ input: { fontFamily: "monospace", fontSize: 12 } }} />
        <Group justify="flex-end">
          <Button variant="default" onClick={onClose}>Close</Button>
          <Button variant="default" onClick={onSave}>Save as file</Button>
          <Button onClick={onCopy}>Copy report</Button>
        </Group>
      </Stack>
    </Modal>
  )
}
