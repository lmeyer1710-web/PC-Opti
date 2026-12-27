import { useEffect, useState } from "react"
import { Badge, Group, Stack, Text } from "@mantine/core"
import { api, isTauri } from "@/lib/api"
import { bigSizeText, driveKindText, type DiskReport } from "@/lib/gameExtras"
import { S } from "@/lib/strings"

/** Where one game lives: how much room it takes and what kind of drive holds it, as Windows reports it. Read-only. */
export function GameDriveSection({ gameId }: { gameId: string }) {
  const [report, setReport] = useState<DiskReport | null>(null)
  const [failed, setFailed] = useState(false)

  useEffect(() => {
    setReport(null)
    setFailed(false)
    api.getDiskReport().then(setReport).catch(() => setFailed(true))
  }, [gameId])

  if (failed) return <Text size="sm" c="dimmed">{S.gameDriveSection.latheCouldNotRead}</Text>
  if (!report) return <Text size="sm" c="dimmed">{S.gameDriveSection.lookingAtTheDrive}</Text>
  const game = report.games.find((g) => g.id === gameId) ?? (isTauri() ? undefined : report.games[0])
  if (!game) return <Text size="sm" c="dimmed">{S.gameDriveSection.latheDidNotFind}</Text>
  const drive = report.drives.find((d) => d.drive === game.drive)

  return (
    <Stack gap="xs">
      {!isTauri() && <Badge color="orange" variant="light" w="fit-content">{S.gameDriveSection.sampleDataNotFrom}</Badge>}
      {game.missing ? (
        <Text size="sm">{S.gameDriveSection.theGameSFolder}</Text>
      ) : (
        <Group gap="md">
          <Text size="sm">{game.bytes === null ? "Size not known" : bigSizeText(game.bytes)}</Text>
          {game.drive && <Text size="sm" c="dimmed">on {game.drive}</Text>}
          {drive && <Badge variant="light" color="gray">{driveKindText(drive.kind)}</Badge>}
        </Group>
      )}
      {drive?.note && <Text size="sm">{drive.note}</Text>}
    </Stack>
  )
}
