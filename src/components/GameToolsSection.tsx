import { useEffect, useState } from "react"
import { Badge, Button, Group, Stack, Text, TextInput } from "@mantine/core"
import { notifications } from "@mantine/notifications"
import { api, isTauri } from "@/lib/api"
import type { GameTool } from "@/lib/gameExtras"

/** Programs the user wants beside this game: a mod manager, a trainer for a single-player game. Lathe only launches them. */
export function GameToolsSection({ gameId }: { gameId: string }) {
  const [tools, setTools] = useState<GameTool[] | null>(null)
  const [adding, setAdding] = useState(false)
  /** The tool being edited, or null when the form adds a new one. */
  const [editing, setEditing] = useState<GameTool | null>(null)
  const [name, setName] = useState("")
  const [path, setPath] = useState("")
  const [error, setError] = useState<string | null>(null)
  const load = () => api.getGameTools(gameId).then(setTools).catch((e) => notifications.show({ color: "red", title: "Couldn't read the tools", message: String(e) }))
  useEffect(() => { setTools(null); setAdding(false); setEditing(null); load() }, [gameId])

  const close = () => { setAdding(false); setEditing(null); setName(""); setPath(""); setError(null) }
  const save = async () => {
    setError(null)
    try {
      if (editing) await api.updateGameTool(editing.id, name || path.split(/[\\/]/).pop()!.replace(/\.exe$/i, ""), path, editing.args)
      else await api.addGameTool(gameId, name || path.split(/[\\/]/).pop()!.replace(/\.exe$/i, ""), path, "")
      close()
      await load()
    } catch (e) { setError(e instanceof Error ? e.message : String(e)) }
  }
  const startEdit = (t: GameTool) => { setEditing(t); setAdding(true); setName(t.name); setPath(t.path); setError(null) }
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
            <Group gap="xs"><Text size="sm">{t.name}</Text>{t.missing && <Badge color="yellow" variant="light">File not found</Badge>}</Group>
            <Text size="xs" c="dimmed" ff="monospace" lineClamp={1} title={t.path}>{t.path}</Text>
            {t.missing && <Text size="xs" c="dimmed">The program is not at this path any more. Edit the path, or remove it.</Text>}
          </Stack>
          <Group gap="xs" wrap="nowrap">
            <Button size="compact-sm" variant="default" onClick={() => launch(t)} disabled={t.missing} aria-label={`Start ${t.name}`}>Start</Button>
            <Button size="compact-sm" variant="subtle" color="gray" onClick={() => startEdit(t)} aria-label={`Edit ${t.name}`}>Edit</Button>
            <Button size="compact-sm" variant="subtle" color="gray" onClick={() => remove(t)} aria-label={`Remove ${t.name}`}>Remove</Button>
          </Group>
        </Group>
      ))}
      {adding ? (
        <Stack gap="xs" maw={560}>
          <TextInput label="Program" description="The full path, like C:\Tools\tool.exe" value={path} onChange={(e) => setPath(e.currentTarget.value)} error={error} />
          <TextInput label="Name" description="Optional. Shown on this page." value={name} onChange={(e) => setName(e.currentTarget.value)} />
          <Group>
            <Button variant="default" onClick={save} disabled={!path.trim()}>{editing ? "Save changes" : "Add tool"}</Button>
            <Button variant="subtle" color="gray" onClick={close}>Cancel</Button>
          </Group>
        </Stack>
      ) : (
        <Group><Button variant="default" size="compact-sm" onClick={() => setAdding(true)}>Add a tool</Button></Group>
      )}
    </Stack>
  )
}
