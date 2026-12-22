import { Button, Code, Group, Modal, ScrollArea, Stack, Text } from "@mantine/core"

interface Props { opened: boolean; text: string; onSend: () => void; onSkip: () => void }

/** The exact text that goes to Claude. Names appear only as network-1 and similar, never in full. */
export function ClaudePreview({ opened, text, onSend, onSkip }: Props) {
  return (
    <Modal opened={opened} onClose={onSkip} title={<Text fw={600}>Send this to Claude?</Text>}>
      <Stack gap="md">
        <Text size="sm" c="dimmed">This is the exact text. The rest of the scan stays on your PC.</Text>
        <ScrollArea.Autosize mah={280}><Code block>{text}</Code></ScrollArea.Autosize>
        <Text size="sm">Left out or replaced: your name, the PC's name, Wi-Fi names, addresses and serial numbers.</Text>
        <Group justify="flex-end" gap="sm">
          <Button variant="default" onClick={onSkip}>Skip Claude</Button>
          <Button onClick={onSend}>Send</Button>
        </Group>
      </Stack>
    </Modal>
  )
}
