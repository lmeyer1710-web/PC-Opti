import { useEffect, useState } from "react"
import { Alert, Badge, Group, Stack, Text, Title } from "@mantine/core"
import { notifications } from "@mantine/notifications"
import { BackupList } from "@/components/BackupList"
import { PageHeader } from "@/components/PageHeader"
import { UpgradeList } from "@/components/UpgradeList"
import { UpgradePreview } from "@/components/UpgradePreview"
import { api, isTauri } from "@/lib/api"
import type { GameUpgrade, UpgradeBackup } from "@/lib/upgrades"

export function Upgrades() {
  const [games, setGames] = useState<GameUpgrade[] | null>(null)
  const [backups, setBackups] = useState<UpgradeBackup[]>([])
  const [previewing, setPreviewing] = useState<GameUpgrade | null>(null)

  const load = async () => {
    // Until the scan can see game files, the desktop app has an honest empty list.
    setGames(await api.getGameUpgrades().catch(() => []))
    setBackups(await api.getUpgradeBackups().catch(() => []))
  }
  useEffect(() => { load() }, [])

  const apply = async (g: GameUpgrade, files: string[]) => {
    for (const f of files) {
      try { await api.applyUpgrade(g.gameId, f) } catch (e) { notifications.show({ color: "red", title: `Couldn't replace ${f}`, message: String(e) }); break }
    }
    await load()
  }
  const restore = async (id: string) => {
    try { await api.restoreUpgrade(id) } catch (e) { notifications.show({ color: "red", title: "Couldn't restore the file", message: String(e) }) }
    await load()
  }

  if (!games) return null
  const anyOffer = games.some((g) => !g.online && g.files.some((f) => f.offer))
  return (
    <Stack gap="xl" maw={1100}>
      <PageHeader title="Game upgrades" context="Upscaler files (DLSS, FSR, XeSS) in your single-player games" />
      {!isTauri() && <Badge color="orange" variant="light" w="fit-content">Sample games, not from this PC</Badge>}
      <Alert variant="default" title="How this works">
        <Text size="sm">
          Some games ship an older copy of these files. Lathe only offers a newer copy it can verify: signed by its maker and on a list of known files that ships inside Lathe. Nothing is downloaded, and nothing changes until you confirm. A newer file sometimes looks better and sometimes breaks a game, and Lathe makes no promise about speed or quality. Games with online anti-cheat are left alone.
        </Text>
      </Alert>
      <Stack gap="sm">
        <Group justify="space-between" align="baseline"><Title order={2}>Your games</Title></Group>
        {games.length > 0 && !anyOffer && <Text size="sm" c="dimmed">No upgrades Lathe can verify yet.</Text>}
        <UpgradeList games={games} onPreview={setPreviewing} />
      </Stack>
      <Stack gap="sm">
        <Title order={2}>Restore</Title>
        <BackupList backups={backups} onRestore={restore} />
      </Stack>
      <UpgradePreview game={previewing} onClose={() => setPreviewing(null)} onApply={apply} />
    </Stack>
  )
}
