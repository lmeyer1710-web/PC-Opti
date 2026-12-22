import { useEffect, useState } from "react"
import { Button, Grid, NavLink, Stack, Switch, Text, Title } from "@mantine/core"
import { PageHeader } from "@/components/PageHeader"
import { api, type Game, type GameProfile } from "@/lib/api"

const groups: { key: keyof GameProfile; label: string }[] = [
  { key: "sessionTweaks", label: "While playing" },
  { key: "nvidia", label: "NVIDIA driver" },
  { key: "cpu", label: "CPU" },
]
// Hardware this PC doesn't have; shown disabled with the reason.
const notHere: Record<string, string> = { "Pin to cache CCD": "Needs a dual-CCD X3D CPU" }

export function Profiles() {
  const [games, setGames] = useState<Game[]>([])
  const [sel, setSel] = useState("")
  const [scanning, setScanning] = useState(true)
  const [draft, setDraft] = useState<GameProfile | null>(null)
  const [active, setActive] = useState(true)
  const [saving, setSaving] = useState(false)

  const pick = (g: Game) => { setSel(g.id); setDraft(structuredClone(g.profile)); setActive(g.profileActive) }
  const scan = async () => {
    setScanning(true)
    const g = await api.getGames().catch(() => [] as Game[])
    setGames(g)
    const same = g.find((x) => x.id === sel)
    if (same) { /* keep the open game and any edits not saved yet */ }
    else if (g[0]) pick(g[0])
    else { setSel(""); setDraft(null) }
    setScanning(false)
  }
  useEffect(() => { scan() }, [])
  const game = games.find((g) => g.id === sel)

  const set = (group: keyof GameProfile, name: string, v: boolean) => setDraft((d) => (d ? { ...d, [group]: { ...d[group], [name]: v } } : d))
  const save = async () => {
    if (!game || !draft) return
    setSaving(true)
    try {
      await api.saveProfile(game.id, draft, active)
      setGames((all) => all.map((g) => (g.id === game.id ? { ...g, profile: structuredClone(draft), profileActive: active } : g)))
    } finally {
      setSaving(false)
    }
  }

  return (
    <Stack gap="lg" maw={1100}>
      <PageHeader
        title="Game profiles"
        context="A profile applies when its game starts and undoes itself when you quit."
        actions={
          <>
            <Button variant="default" onClick={scan} loading={scanning}>Rescan games</Button>
            <Button onClick={save} loading={saving} disabled={!game}>Save profile</Button>
          </>
        }
      />
      <Grid gap="xl">
        <Grid.Col span={4}>
          <Stack gap={2}>
            {!scanning && games.length === 0 && <Text size="sm" c="dimmed">No installed games found on your drives.</Text>}
            {games.map((g) => (
              <NavLink key={g.id} label={g.name} description={g.profileActive ? "Profile on" : undefined} active={g.id === sel} onClick={() => pick(g)} variant="light" />
            ))}
          </Stack>
        </Grid.Col>
        <Grid.Col span={8}>
          {game && draft && (
            <Stack gap="lg">
              <Stack gap={2}>
                <Title order={2}>{game.name}</Title>
                <Text size="sm" c="dimmed">{game.store}{game.lastPlayed ? ` · Last played ${game.lastPlayed.slice(0, 10)}` : ""}</Text>
              </Stack>
              <Switch label="Use a profile for this game" checked={active} onChange={(e) => setActive(e.currentTarget.checked)} />
              {groups.map(({ key, label }) => (
                <Stack key={key} gap="sm" opacity={active ? 1 : 0.45}>
                  <Title order={3}>{label}</Title>
                  {Object.entries(draft[key]).map(([name, on]) => (
                    <Switch
                      key={name}
                      label={name}
                      description={notHere[name]}
                      checked={on && !notHere[name]}
                      disabled={!active || !!notHere[name]}
                      onChange={(e) => set(key, name, e.currentTarget.checked)}
                    />
                  ))}
                </Stack>
              ))}
            </Stack>
          )}
        </Grid.Col>
      </Grid>
    </Stack>
  )
}
