import { useEffect, useState } from "react"
import { Button, Group, List, Modal, Stack, Text } from "@mantine/core"
import { api } from "@/lib/api"
import { go } from "@/lib/nav"
import { hasWelcomed, markWelcomed } from "@/lib/welcome"

const steps = [
  ["Lathe checks this PC.", "It reads your settings, drivers, crash history and Wi-Fi history. Only the optional Claude check sends anything, and you see exactly what first."],
  ["A restore point comes first.", "Before Lathe changes anything, it makes a Windows restore point."],
  ["Every change can be undone.", "Restore & log lists each change with an Undo button."],
]

/** Three short steps, shown once on a first run. It waits when release notes are about to show, so two dialogs never stack. */
export function WelcomeDialog() {
  const [open, setOpen] = useState(false)
  useEffect(() => {
    if (hasWelcomed()) return
    api.getChangelog().then((c) => setOpen(!c), () => setOpen(true))
  }, [])
  const close = () => { markWelcomed(); setOpen(false) }
  return (
    <Modal opened={open} onClose={close} title={<Text fw={600}>Welcome to Lathe</Text>}>
      <Stack gap="md">
        <List type="ordered" spacing="sm" size="sm">
          {steps.map(([lead, text]) => (
            <List.Item key={lead}><Text size="sm" component="span" fw={600}>{lead}</Text> <Text size="sm" component="span" c="dimmed">{text}</Text></List.Item>
          ))}
        </List>
        <Group justify="flex-end">
          <Button variant="default" onClick={close}>Not now</Button>
          <Button onClick={() => { close(); go("health") }}>Run a health check</Button>
        </Group>
      </Stack>
    </Modal>
  )
}
