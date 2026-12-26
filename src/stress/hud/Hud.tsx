import { Badge, Button, Group, Stack } from "@mantine/core"
import { stressStore } from "../state"
import { DemolitionPanel } from "./DemolitionPanel"
import { GameToolbar } from "./GameToolbar"
import { LoadControl } from "./LoadControl"
import { StatsPanel } from "./StatsPanel"
import { StatusOverlay } from "./StatusOverlay"
import { useStress } from "./useStress"

/** The overlay on the game. Each corner is its own box, so the rest of the window stays free for the mouse.
 *  `onStop` ends the test; by default it asks the game, which closes this window that Lathe opened. */
export function Hud({ onStop = () => stressStore.controls.stop() }: { onStop?: () => void }) {
  const s = useStress()
  if (s.error) return <StatusOverlay loading={false} error={s.error} onStop={onStop} />
  return (
    <>
      <Stack gap={6} pos="fixed" top={12} left={12}>
        <StatsPanel s={s} />
        {s.game === "demolition" && s.demo && <DemolitionPanel d={s.demo} />}
      </Stack>
      <Stack gap={6} align="flex-end" pos="fixed" top={12} right={12}>
        <Group gap="xs">
          <Badge variant="light" size="lg">Stress test running</Badge>
          <Button onClick={onStop}>Stop test</Button>
        </Group>
        <LoadControl level={s.level} auto={s.auto} onLevel={(n) => stressStore.controls.setLevel(n)} onAuto={(b) => stressStore.controls.setAuto(b)} />
      </Stack>
      <Stack pos="fixed" bottom={12} left={12}>
        <GameToolbar s={s} />
      </Stack>
      <StatusOverlay loading={s.loading} error={null} onStop={onStop} />
    </>
  )
}
