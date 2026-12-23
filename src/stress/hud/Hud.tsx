import { Badge, Button, Stack, Text } from "@mantine/core"
import { stressStore } from "../state"
import { LoadControl } from "./LoadControl"
import { StatsPanel } from "./StatsPanel"
import { useStress } from "./useStress"

/** The overlay on the game. Each corner is its own box, so the rest of the window stays free for the mouse.
 *  `onStop` ends the test; by default it closes this window, which Lathe opened. */
export function Hud({ onStop = () => window.close() }: { onStop?: () => void }) {
  const s = useStress()
  return (
    <>
      <Stack gap={4} pos="fixed" top={16} left={16}>
        <StatsPanel s={s} />
        <Text size="xs" c="dimmed" maw={250}>WASD to move or drive, F for a car, Q and E to turn the camera.</Text>
      </Stack>
      <Stack gap="xs" align="flex-end" pos="fixed" top={16} right={16}>
        <LoadControl level={s.level} auto={s.auto} onLevel={(n) => stressStore.controls.setLevel(n)} onAuto={(b) => stressStore.controls.setAuto(b)} />
        <Button onClick={onStop}>Stop test</Button>
      </Stack>
      <Badge color="yellow" variant="light" size="lg" pos="fixed" bottom={16} left="calc(50% - 90px)">Stress test running</Badge>
    </>
  )
}
