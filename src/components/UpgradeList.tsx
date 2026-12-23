import { Badge, Group, Stack, Table, Text } from "@mantine/core"
import { Reveal } from "@/components/Reveal"
import { RowAction } from "@/components/RowAction"
import { kindShort, type GameUpgrade } from "@/lib/upgrades"

interface Props {
  games: GameUpgrade[]
  onPreview: (g: GameUpgrade) => void
}

/** One row per game: the upscaler files it ships and their versions. Online games are left alone and show no button. */
export function UpgradeList({ games, onPreview }: Props) {
  if (!games.length) return <Text size="sm" c="dimmed">No games with upscaler files were found.</Text>
  return (
    <Table layout="fixed">
      <Table.Thead>
        <Table.Tr>
          <Table.Th w="28%">Game</Table.Th>
          <Table.Th>Upscaler files</Table.Th>
          <Table.Th w="22%" />
        </Table.Tr>
      </Table.Thead>
      <Table.Tbody>
        {games.map((g, i) => {
          const offers = g.files.filter((f) => f.offer).length
          return (
            <Reveal key={g.gameId} index={i}>{(st) => (
              <Table.Tr style={st}>
                <Table.Td><Stack gap={2}><Text size="sm">{g.name}</Text>{g.running && <Badge variant="default" w="fit-content">Running</Badge>}</Stack></Table.Td>
                <Table.Td>
                  <Group gap="xs">{g.files.map((f) => <Badge key={f.file} variant="default" title={f.file}>{kindShort[f.kind]} {f.version}</Badge>)}</Group>
                </Table.Td>
                <Table.Td ta="right">
                  {g.online
                    ? <Text size="sm" c="dimmed">Online game, left alone</Text>
                    : offers > 0
                      ? <RowAction onClick={() => onPreview(g)}>{offers === 1 ? "Preview" : `Preview ${offers} files`}</RowAction>
                      : <Text size="sm" c="dimmed">Nothing to replace</Text>}
                </Table.Td>
              </Table.Tr>
            )}</Reveal>
          )
        })}
      </Table.Tbody>
    </Table>
  )
}
