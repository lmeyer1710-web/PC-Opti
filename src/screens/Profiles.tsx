import { day } from "@/lib/format"
import { useEffect, useState } from "react"
import { Avatar, Button, Grid, Group, NavLink, Stack, Switch, Text, Title } from "@mantine/core"
import { CrashCards } from "@/components/CrashCards"
import { GameDriveSection } from "@/components/GameDriveSection"
import { GameReadinessSection } from "@/components/GameReadinessSection"
import { GameSavesSection } from "@/components/GameSavesSection"
import { GameToolsSection } from "@/components/GameToolsSection"
import { GameUpgradeSection } from "@/components/GameUpgradeSection"
import { SettingsShortcuts } from "@/components/SettingsShortcuts"
import { ConflictNotice } from "@/components/ConflictNotice"
import { PageHeader } from "@/components/PageHeader"
import { UpgradePreview } from "@/components/UpgradePreview"
import { notifications } from "@mantine/notifications"
import { api, isTauri, SESSION_TWEAKS, type Game, type GameProfile } from "@/lib/api"
import type { CrashGroup } from "@/lib/crashes"
import type { GameUpgrade, UpgradeBackup } from "@/lib/upgrades"

const exeName = (p: string) => p.split(/[\\/]/).pop()?.toLowerCase() ?? ""

// Only the first group is applied by the game watcher today; the others are saved with the profile.
const groups: { key: keyof GameProfile; label: string; live: boolean }[] = [
  { key: "registry", label: "Windows settings", live: true },
  { key: "sessionTweaks", label: "While playing", live: false },
  { key: "nvidia", label: "NVIDIA driver", live: false },
  { key: "cpu", label: "CPU", live: false },
]
// Hardware this PC doesn't have; shown disabled with the reason.
const notHere: Record<string, string> = { "Pin to cache CCD": "Needs a dual-CCD X3D CPU" }

// The icon is read from the game's exe in the backend, one game at a time when it is first shown;
// until then, and when there is none (or in the browser), a letter stands in.
const iconCache = new Map<string, string | null>()
function GameIcon({ id, name, size }: { id: string; name: string; size: number }) {
  const [url, setUrl] = useState<string | null>(iconCache.get(id) ?? null)
  useEffect(() => {
    if (iconCache.has(id)) { setUrl(iconCache.get(id) ?? null); return }
    let live = true
    api.getGameIcon(id).then((u) => { iconCache.set(id, u); if (live) setUrl(u) })
    return () => { live = false }
  }, [id])
  return <Avatar src={url} size={size} radius="sm" color="gray" alt="">{name.trim().charAt(0).toUpperCase()}</Avatar>
}

export function Profiles() {
  const [games, setGames] = useState<Game[]>([])
  const [sel, setSel] = useState("")
  const [scanning, setScanning] = useState(true)
  const [draft, setDraft] = useState<GameProfile | null>(null)
  const [active, setActive] = useState(true)
  const [saving, setSaving] = useState(false)
  const [running, setRunning] = useState<string[]>([])
  const [launching, setLaunching] = useState(false)
  const [launchError, setLaunchError] = useState("")
  const [crashes, setCrashes] = useState<CrashGroup[]>([])
  const [upgrades, setUpgrades] = useState<GameUpgrade[]>([])
  const [backups, setBackups] = useState<UpgradeBackup[]>([])
  const [previewing, setPreviewing] = useState<GameUpgrade | null>(null)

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
  // Per-game extras come from other checks; if one cannot be read, its section simply says nothing was found.
  const loadExtras = () => {
    api.getCrashGroups().then(setCrashes, () => setCrashes([]))
    api.getGameUpgrades().then(setUpgrades, () => setUpgrades([]))
    api.getUpgradeBackups().then(setBackups, () => setBackups([]))
  }
  useEffect(loadExtras, [])
  const applyUpgrade = async (g: GameUpgrade, files: string[]) => {
    for (const f of files) {
      try { await api.applyUpgrade(g.gameId, f) } catch (e) { notifications.show({ color: "red", title: `Couldn't replace ${f}`, message: String(e) }); break }
    }
    loadExtras()
  }
  const restoreUpgrade = async (id: string) => {
    try { await api.restoreUpgrade(id) } catch (e) { notifications.show({ color: "red", title: "Couldn't restore the file", message: String(e) }) }
    loadExtras()
  }
  useEffect(() => {
    api.watcherRunning().then(setRunning).catch(() => {})
    return api.onWatcherRunning(setRunning)
  }, [])
  const game = games.find((g) => g.id === sel)
  const gameCrashes = crashes.filter((c) => game && exeName(game.exe) === c.program.toLowerCase())
  const gameUpgrade = upgrades.find((u) => game && (u.gameId === game.id || u.name.toLowerCase() === game.name.toLowerCase()))
  const gameBackups = backups.filter((b) => game && b.gameName.toLowerCase() === game.name.toLowerCase())

  const set = (group: keyof GameProfile, name: string, v: boolean) => setDraft((d) => (d ? { ...d, [group]: { ...d[group], [name]: v } } : d))
  const launch = async () => {
    if (!game) return
    setLaunching(true)
    setLaunchError("")
    try { await api.launchGame(game.id) }
    catch (e) { setLaunchError(String(e)) }
    finally { setLaunching(false) }
  }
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
        title="Games"
        context="One page per game: its profile, its upscaler files and its crashes. A profile applies when the game starts and undoes itself when you quit."
        actions={
          <>
            <Button variant="default" onClick={scan} loading={scanning}>Rescan games</Button>
            <Button variant="default" onClick={save} loading={saving} disabled={!game}>Save profile</Button>
          </>
        }
      />
      <ConflictNotice action="gameFiles" />
      <Grid gap="xl">
        <Grid.Col span={4}>
          <Stack gap={2}>
            {!scanning && games.length === 0 && <Text size="sm" c="dimmed">No installed games found on your drives.</Text>}
            {games.map((g) => (
              <NavLink key={g.id} label={g.name} leftSection={<GameIcon id={g.id} name={g.name} size={28} />} description={running.includes(g.id) ? <Text span size="xs" c="green">Running, profile applied</Text> : g.profileActive ? "Profile on" : undefined} active={g.id === sel} onClick={() => pick(g)} variant="light" />
            ))}
          </Stack>
        </Grid.Col>
        <Grid.Col span={8}>
          {game && draft && (
            <Stack gap="lg">
              <Group justify="space-between" wrap="nowrap">
                <Group gap="md" wrap="nowrap">
                  <GameIcon id={game.id} name={game.name} size={48} />
                  <Stack gap={2}>
                    <Title order={2}>{game.name}</Title>
                    <Text size="sm" c="dimmed">{game.store}{game.lastPlayed ? ` · Last played ${day(game.lastPlayed)}` : ""}</Text>
                  </Stack>
                </Group>
                <Button onClick={launch} loading={launching} disabled={running.includes(game.id)}>{active ? "Launch with its profile" : "Launch"}</Button>
              </Group>
              {launchError && <Text size="sm" c="red">{launchError}</Text>}
              <CrashCards groups={gameCrashes} sample={!isTauri()} title="Last crash" order={3} />
              <Stack gap="sm">
                <Title order={3}>Readiness</Title>
                <GameReadinessSection gameId={game.id} />
              </Stack>
              <Stack gap="sm"><Title order={3}>Profile</Title>
              <Switch label="Use a profile for this game" checked={active} onChange={(e) => setActive(e.currentTarget.checked)} />
              {groups.filter(({ key }) => key !== "registry" || Object.keys(draft.registry).length > 0).map(({ key, label, live }) => (
                <Stack key={key} gap="sm" opacity={active ? 1 : 0.45}>
                  <Title order={4} fz="md">{label}</Title>
                  {!live && <Text size="sm" c="dimmed">Not available yet. Nothing here is applied while you play.</Text>}
                  {Object.entries(draft[key]).map(([name, on]) => (
                    <Switch
                      key={name}
                      label={key === "registry" ? SESSION_TWEAKS[name] ?? name : name}
                      description={notHere[name]}
                      checked={live && on && !notHere[name]}
                      disabled={!active || !live || !!notHere[name]}
                      onChange={(e) => set(key, name, e.currentTarget.checked)}
                    />
                  ))}
                </Stack>
              ))}
              </Stack>
              <Stack gap="sm">
                <Title order={3}>Upgrades</Title>
                <GameUpgradeSection upgrade={gameUpgrade} backups={gameBackups} onPreview={setPreviewing} onRestore={restoreUpgrade} onReapply={() => gameUpgrade && setPreviewing(gameUpgrade)} sample={!isTauri()} />
              </Stack>
              <Stack gap="sm">
                <Title order={3}>Windows settings</Title>
                <Text size="sm" c="dimmed">Pages in Windows Settings that matter for games. Lathe opens them and changes nothing.</Text>
                <SettingsShortcuts />
              </Stack>
              <Stack gap="sm">
                <Title order={3}>Drive</Title>
                <GameDriveSection gameId={game.id} />
              </Stack>
              <Stack gap="sm">
                <Title order={3}>Saves</Title>
                <GameSavesSection gameId={game.id} gameName={game.name} />
              </Stack>
              <Stack gap="sm">
                <Title order={3}>Tools</Title>
                <GameToolsSection gameId={game.id} />
              </Stack>
            </Stack>
          )}
        </Grid.Col>
      </Grid>
      <UpgradePreview game={previewing} onClose={() => setPreviewing(null)} onApply={applyUpgrade} />
    </Stack>
  )
}
