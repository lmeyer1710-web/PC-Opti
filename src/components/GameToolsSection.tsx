import { useEffect, useState } from "react"
import { Badge, Button, Group, Stack, Text, TextInput } from "@mantine/core"
import { notifications } from "@mantine/notifications"
import { api, isTauri } from "@/lib/api"
import type { GameTool } from "@/lib/gameExtras"

/** Programs the user wants beside this game: a mod manager, a trainer for a single-player game. Lathe only launches them. */
export function GameToolsSection({ gameId }: { gameId: string }) {
  const [tools, setTools] = useState<GameTool[] | null>(null)
  const [adding, setAdding] = useState(false)
  const [name, setName] = useState("")
  const [path, setPath] = useState("")
  const [error, setError] = useState<string | null>(null)
  const load = () => api.getGameTools(gameId).then(setTools).catch((e) => notifications.show({ color: "red", title: "Couldn't read the tools", message: String(e) }))
  useEffect(() => { setTools(null); setAdding(false); load() }, [gameId])

  const add = async () => {
    setError(null)
    try { await api.addGameTool(gameId, name || path.split(/[\\/]/).pop()!.replace(/\.exe$/i, ""), path, ""); setName(""); setPath(""); setAdding(false); await load() } catch (e) { setError(e instanceof Error ? e.message : String(e)) }
  }
  const launch = (t: GameTool) => api.launchGameTool(gameId, t.id).catch((e) => notifications.show({ color: "red", title: `Couldn't start ${t.name}`, message: String(e) }))
  const remove = async (t: GameTool) => { await api.removeGameTool(t.id); await load() }

  if (!tools) return <Text size="sm" c="dimmed">Reading tools</Text>
  return (
    <Stack gap="sm">
      {!isTauri() && <Badge color="orange" variant="light" w="fit-content">Sample data, not from this PC</Badge>}
      {tools.length === 0 && !adding && <Text size="sm" c="dimmed">No tools added. Add a mod manager or another program you use with this game, and Lathe will start it for you.</Text>}
      {tools.map((t) => (
        <Group key={t.id} justify="space-between" wrap="nowrap">
          <Stack gap={0}>
            <Text size="sm">{t.name}</Text>
            <Text size="xs" c="dimmed" ff="monospace" lineClamp={1} title={t.path}>{t.path}</Text>
          </Stack>
          <Group gap="xs" wrap="nowrap">
            <Button size="compact-sm" variant="default" onClick={() => launch(t)} aria-label={`Start ${t.name}`}>Start</Button>
            <Button size="compact-sm" variant="subtle" color="gray" onClick={() => remove(t)} aria-label={`Remove ${t.name}`}>Remove</Button>
          </Group>
        </Group>
      ))}
      {adding ? (
        <Stack gap="xs" maw={560}>
          <TextInput label="Program" description="The full path, like C:\Tools\tool.exe" value={path} onChange={(e) => setPath(e.currentTarget.value)} error={error} />
          <TextInput label="Name" description="Optional. Shown on this page." value={name} onChange={(e) => setName(e.currentTarget.value)} />
          <Group>
            <Button variant="default" onClick={add} disabled={!path.trim()}>Add tool</Button>
            <Button variant="subtle" color="gray" onClick={() => { setAdding(false); setError(null) }}>Cancel</Button>
          </Group>
        </Stack>
      ) : (
        <Group><Button variant="default" size="compact-sm" onClick={() => setAdding(true)}>Add a tool</Button></Group>
      )}
    </Stack>
  )
}
