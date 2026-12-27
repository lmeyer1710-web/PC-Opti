import { useEffect, useState } from "react"
import { Badge, Stack, Table, Text } from "@mantine/core"
import { api, isTauri } from "@/lib/api"
import { readinessLabel, type GameReadiness, type ReadinessState } from "@/lib/gameExtras"
import { S } from "@/lib/strings"

const color: Record<ReadinessState, string> = { ok: "green", needsAttention: "orange", notMeasured: "gray" }

/** One list for a game: what Lathe can check for it, each row fine, worth a look or not measured. No score, no promise. */
export function GameReadinessSection({ gameId }: { gameId: string }) {
  const [r, setR] = useState<GameReadiness | null>(null)
  const [failed, setFailed] = useState(false)

  useEffect(() => {
    setR(null)
    setFailed(false)
    api.getGameReadiness(gameId).then(setR).catch(() => setFailed(true))
  }, [gameId])

  if (failed) return <Text size="sm" c="dimmed">{S.gameReadinessSection.latheCouldNotRead}</Text>
  if (!r) return <Text size="sm" c="dimmed">{S.gameReadinessSection.checkingThisGame}</Text>
  return (
    <Stack gap="xs">
      {!isTauri() && <Badge color="orange" variant="light" w="fit-content">{S.gameReadinessSection.sampleDataNotFrom}</Badge>}
      <Table layout="fixed">
        <Table.Tbody>
          {r.rows.map((row) => (
            <Table.Tr key={row.check}>
              <Table.Td w={220}><Text size="sm" fw={500}>{row.title}</Text></Table.Td>
              <Table.Td><Text size="sm" c="dimmed">{row.text}</Text></Table.Td>
              <Table.Td w={120} ta="right"><Badge variant="light" color={color[row.state]}>{readinessLabel[row.state]}</Badge></Table.Td>
            </Table.Tr>
          ))}
        </Table.Tbody>
      </Table>
    </Stack>
  )
}
