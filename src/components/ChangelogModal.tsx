import { useEffect, useState } from "react"
import { Anchor, Button, Group, Modal, ScrollArea, Text } from "@mantine/core"
import { ReleaseNotes } from "@/components/ReleaseNotes"
import { api, type ChangelogInfo } from "@/lib/api"

/** After an update, shows that version's GitHub release notes once. */
export function ChangelogModal() {
  const [info, setInfo] = useState<ChangelogInfo | null>(null)
  useEffect(() => { api.getChangelog().then(setInfo).catch(() => {}) }, [])
  const close = () => { setInfo(null); api.markChangelogSeen().catch(() => {}) }
  return (
    <Modal opened={info !== null} onClose={close} size="lg" title={<Text fw={600}>{info ? `What's new in ${info.version}` : ""}</Text>}>
      {info && (
        <>
          <ScrollArea.Autosize mah="60vh" type="auto" offsetScrollbars>
            {info.body ? <ReleaseNotes markdown={info.body} /> : <Text size="sm" c="dimmed">PC-Opti updated to {info.version}. The release notes could not be loaded right now.</Text>}
          </ScrollArea.Autosize>
          <Group justify="space-between" mt="md">
            <Anchor size="sm" onClick={() => api.openReleasePage(info.tag).catch(() => {})}>View on GitHub</Anchor>
            <Button variant="default" onClick={close}>Close</Button>
          </Group>
        </>
      )}
    </Modal>
  )
}
