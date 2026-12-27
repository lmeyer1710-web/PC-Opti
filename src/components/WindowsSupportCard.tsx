import { useEffect, useState } from "react"
import { Badge, Card, Group, Stack, Text } from "@mantine/core"
import { api } from "@/lib/api"
import type { SupportCard } from "@/lib/support"
import { S } from "@/lib/strings"

interface Props {
  /** Given in stories and tests. When left out the card asks the app (nothing is shown in the browser). */
  card?: SupportCard | null
}

const LABEL: Record<SupportCard["state"], string> = { ended: "Support ended", supported: "Supported", unknown: "Not checked" }

/**
 * Whether Microsoft still supports this version of Windows, with where the date came from and when it was read.
 * Information only: no button, and it never says what to buy or install.
 */
export function WindowsSupportCard({ card }: Props) {
  const [read, setRead] = useState<SupportCard | null>(null)
  useEffect(() => {
    if (card !== undefined) return
    let alive = true
    api.getWindowsSupport().then((c) => { if (alive) setRead(c) }).catch(() => {})
    return () => { alive = false }
  }, [card])
  const c = card === undefined ? read : card
  if (!c) return null
  return (
    <Card withBorder padding="md" aria-label={S.windowsSupportCard.windowsSupport}>
      <Stack gap={6}>
        <Group gap="sm">
          <Text fw={600}>{c.product ?? "Windows support"}</Text>
          <Badge variant="light" color={c.state === "ended" ? "yellow" : "gray"}>{LABEL[c.state]}</Badge>
        </Group>
        <Text size="sm">{c.text}</Text>
        {c.sourceTitle && (
          <Text size="xs" c="dimmed">
            Source: {c.sourceTitle}{c.sourceUrl ? ` (${c.sourceUrl.replace(/^https:\/\//, "")})` : ""}.
            {c.checkedOn ? ` Read on ${c.checkedOn}${c.expires ? `, trusted until ${c.expires}` : ""}.` : ""}
          </Text>
        )}
      </Stack>
    </Card>
  )
}
