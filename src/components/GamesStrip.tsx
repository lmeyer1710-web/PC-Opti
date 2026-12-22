import { Group, Stack, Text, UnstyledButton } from "@mantine/core"
import type { Game } from "@/lib/api"
import { day } from "@/lib/format"

interface Props {
  games: Game[]
  onOpen: (game: Game) => void
}

const status = (g: Game) => [g.profileActive ? "Profile on" : "No profile", g.lastPlayed ? `played ${day(g.lastPlayed)}` : null].filter(Boolean).join(" · ")

/** The games to jump back into: name and one status line each, one click to its page. */
export function GamesStrip({ games, onOpen }: Props) {
  if (!games.length) return null
  return (
    <Group gap="md" align="stretch">
      {games.map((g) => (
        <UnstyledButton key={g.id} onClick={() => onOpen(g)} aria-label={`Open ${g.name}`} px="md" py="sm" bd="1px solid var(--mantine-color-dark-4)" bdrs="sm" miw={200}>
          <Stack gap={2}>
            <Text size="sm" fw={500}>{g.name}</Text>
            <Text size="xs" c="dimmed">{status(g)}</Text>
          </Stack>
        </UnstyledButton>
      ))}
    </Group>
  )
}
