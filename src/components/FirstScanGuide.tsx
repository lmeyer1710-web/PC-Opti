import { Anchor, Button, List, Stack, Text, Title } from "@mantine/core"

interface Props {
  onStart: () => void
  /** Go to the scan options (symptoms, deep check, Claude) instead of starting right away. */
  onOptions: () => void
}

/**
 * The page before a PC's first full scan: what will be read, what needs administrator rights, what is never sent,
 * and one Start button. Plain words; the wording follows "What Lathe never does".
 */
export function FirstScanGuide({ onStart, onOptions }: Props) {
  return (
    <Stack gap="xl" maw={720}>
      <Stack gap="xs">
        <Title order={2}>Before your first scan</Title>
        <Text size="sm" c="dimmed">The scan only reads. It changes nothing on your PC, and it takes a few minutes.</Text>
      </Stack>
      <Stack gap="xs">
        <Title order={3} size="h4">What it reads</Title>
        <List size="sm" spacing={4}>
          <List.Item>Windows' own logs: crashes, restarts, Wi-Fi and network events, driver and update problems.</List.Item>
          <List.Item>Settings that affect stability: power, graphics, services, startup, Windows Update, drive health.</List.Item>
          <List.Item>How your drives and Wi-Fi have been behaving, as Windows recorded it.</List.Item>
        </List>
      </Stack>
      <Stack gap="xs">
        <Title order={3} size="h4">What needs administrator rights</Title>
        <Text size="sm">Some readings, such as drive wear counters and parts of the reliability history, can only be read as an administrator. Without them Lathe says "not checked" for that reading. It never counts a reading it could not take as fine.</Text>
      </Stack>
      <Stack gap="xs">
        <Title order={3} size="h4">What is never sent</Title>
        <List size="sm" spacing={4}>
          <List.Item>Nothing leaves your PC during the scan. Crash dumps and logs are never uploaded.</List.Item>
          <List.Item>Claude is optional and off until you turn it on. If you do, you read the exact text first and press Send or Skip.</List.Item>
          <List.Item>Your name, the PC's name, Wi-Fi names, addresses and serial numbers are left out or replaced.</List.Item>
        </List>
      </Stack>
      <Stack gap="xs">
        <Title order={3} size="h4">What changes</Title>
        <Text size="sm">Nothing changes on a first scan. Later, any fix is shown first, logged, and can be undone.</Text>
      </Stack>
      <Stack gap="sm" align="flex-start">
        <Button onClick={onStart}>Start the first scan</Button>
        <Anchor size="sm" component="button" onClick={onOptions}>Choose options first</Anchor>
      </Stack>
    </Stack>
  )
}
