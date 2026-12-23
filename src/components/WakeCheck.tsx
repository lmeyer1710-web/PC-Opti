import { useState } from "react"
import { Alert, Badge, Button, Code, Collapse, Group, List, Stack, Text } from "@mantine/core"
import { useDisclosure } from "@mantine/hooks"
import { api, isTauri } from "@/lib/api"
import type { WakeView } from "@/lib/wake"

/** Who woke the PC last. Runs two read-only Windows commands only when asked; what it says about causes is a guess to check. */
export function WakeCheck() {
  const [view, setView] = useState<WakeView | null>(null)
  const [busy, setBusy] = useState(false)
  const [failed, setFailed] = useState(false)
  const [raw, { toggle }] = useDisclosure(false)

  const run = async () => {
    setBusy(true)
    setFailed(false)
    try { setView(await api.getWakeReport()) } catch { setFailed(true) } finally { setBusy(false) }
  }

  return (
    <Stack gap="sm">
      <Group gap="md">
        <Button variant="default" onClick={run} loading={busy}>{view ? "Check again" : "Check what woke this PC"}</Button>
        {!isTauri() && <Badge color="orange" variant="light">Sample data, not from this PC</Badge>}
      </Group>
      {failed && <Text size="sm" c="dimmed">The wake check could not run.</Text>}
      {view?.state === "needsAdmin" && <Alert color="gray" variant="light" title="Windows wants an administrator for this">{view.note}</Alert>}
      {view?.state === "unavailable" && <Alert color="gray" variant="light" title="Couldn't read it">{view.note}</Alert>}
      {view?.state === "ok" && (
        <Stack gap="xs">
          {view.points.length === 0
            ? <Text size="sm">Windows did not name anything that points at a cause. That is not proof that nothing woke it.</Text>
            : <List size="sm" spacing="xs">{view.points.map((p) => <List.Item key={p}>{p}</List.Item>)}</List>}
          <Text size="xs" c="dimmed">These are guesses from what Windows printed, a place to look rather than a diagnosis. Nothing is stored and nothing is changed.</Text>
          {view.note && <Text size="sm" c="dimmed">{view.note}</Text>}
          <Button variant="subtle" size="xs" w="fit-content" onClick={toggle}>{raw ? "Hide what Windows printed" : "Show what Windows printed"}</Button>
          <Collapse expanded={raw}>
            <Stack gap="xs">
              <Code block>{view.lastWake || "Nothing."}</Code>
              <Code block>{view.timers || "Nothing."}</Code>
            </Stack>
          </Collapse>
        </Stack>
      )}
    </Stack>
  )
}
