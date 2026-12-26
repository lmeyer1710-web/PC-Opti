import { Button, Center, Group, Loader, Overlay, Stack, Text } from "@mantine/core"
import { useReducedMotion } from "@mantine/hooks"

/** Covers the window while the city is built, or when the 3D test can't start at all. */
export function StatusOverlay({ loading, error, onStop }: { loading: boolean; error: string | null; onStop: () => void }) {
  // The spinner is the only motion, and it goes when Windows asks for reduced motion; the words say the same thing.
  const still = useReducedMotion()
  if (error) return (
    <Overlay fixed zIndex={300}>
      <Center h="100%" p="xl">
        <Stack align="center" gap="sm" maw={480}>
          <Text ta="center" role="alert">{error}</Text>
          <Button onClick={onStop}>Stop test</Button>
        </Stack>
      </Center>
    </Overlay>
  )
  if (!loading) return null
  return (
    <Overlay fixed zIndex={300}>
      <Center h="100%">
        <Group gap="sm" role="status">
          {!still && <Loader size="sm" />}
          <Text c="dimmed">Building the city…</Text>
        </Group>
      </Center>
    </Overlay>
  )
}
