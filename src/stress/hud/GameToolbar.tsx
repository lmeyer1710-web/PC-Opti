import { Button, Group, Kbd, Paper, Stack, Text } from "@mantine/core"
import type { MouseEvent } from "react"
import { stressStore } from "../state"
import { HELP, NOT_A_SCORE } from "./help"
import type { HudState } from "./useStress"

interface Action { label: string; key?: string; run: () => void }

/** The game's buttons along the bottom, each with its key, and the key hints under them. */
export function GameToolbar({ s }: { s: HudState }) {
  const c = stressStore.controls
  const demolition = s.game === "demolition"
  const actions: Action[] = demolition
    ? [
        { label: "Detonate", key: "B", run: () => c.detonate() },
        { label: `Debris: ${s.demo?.debris ?? "auto"}`, run: () => c.cycleDebris() },
        { label: "Reset", key: "R", run: () => c.reset() },
        { label: "Switch game", key: "Tab", run: () => c.switchGame() },
      ]
    : [
        { label: s.running ? "Stop run" : "Repeatable run", run: () => c.toggleRun() },
        { label: "Switch game", key: "Tab", run: () => c.switchGame() },
      ]
  // The game reads the keyboard itself, so a clicked button lets go of the focus: Space (jump) must not press it again.
  const press = (a: Action) => (e: MouseEvent<HTMLButtonElement>) => { e.currentTarget.blur(); a.run() }
  return (
    <Paper maw={720} aria-label="Game">
      <Stack gap={6}>
        <Group gap={6}>
          {actions.map((a) => (
            <Button key={a.key ?? a.label} variant="default" onClick={press(a)} rightSection={a.key && <Kbd>{a.key}</Kbd>}>{a.label}</Button>
          ))}
        </Group>
        {!demolition && s.runNote && <Text size="xs" role="status">{s.runNote}</Text>}
        <Text size="xs" c="dimmed">{HELP[s.game]}</Text>
        <Text size="xs" c="dimmed">{NOT_A_SCORE}</Text>
      </Stack>
    </Paper>
  )
}
