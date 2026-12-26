import { useEffect, useState } from "react"
import { Button, SimpleGrid, Stack, Text } from "@mantine/core"
import { notifications } from "@mantine/notifications"
import { api } from "@/lib/api"
import type { SettingsShortcut } from "@/lib/settingsLinks"

/** Buttons that open Windows' own Settings pages that matter for games. They open the page and change nothing. */
export function SettingsShortcuts() {
  const [pages, setPages] = useState<SettingsShortcut[]>([])
  useEffect(() => { api.getSettingsShortcuts().then(setPages).catch(() => setPages([])) }, [])
  const open = (p: SettingsShortcut) => api.openSettingsPage(p.id).catch((e) => notifications.show({ color: "red", title: `Couldn't open ${p.title}`, message: e instanceof Error ? e.message : String(e) }))
  if (!pages.length) return null
  return (
    <SimpleGrid cols={{ base: 1, sm: 2 }} spacing="md">
      {pages.map((p) => (
        <Stack key={p.id} gap={4} align="flex-start">
          <Button variant="default" size="compact-md" onClick={() => open(p)} aria-label={`Open ${p.title}`}>{p.title}</Button>
          <Text size="xs" c="dimmed">{p.hint}</Text>
        </Stack>
      ))}
    </SimpleGrid>
  )
}
