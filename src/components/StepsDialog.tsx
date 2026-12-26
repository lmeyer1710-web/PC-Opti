import { S } from "@/lib/strings"
import { Button, Group, List, Modal, Stack, Text } from "@mantine/core"
import type { Opinion } from "@/lib/scan"

/** Manual steps for something Lathe will not change itself, like a driver rollback or a BIOS setting. */
export function StepsDialog({ opinion, onClose }: { opinion: Opinion | null; onClose: () => void }) {
  return (
    <Modal opened={!!opinion} onClose={onClose} title={<Text fw={600}>{opinion?.steps.title}</Text>}>
      {opinion && (
        <Stack gap="md">
          <Text size="sm" c="dimmed">{opinion.steps.text}</Text>
          <List type="ordered" size="sm" spacing="xs">{opinion.steps.items.map((s) => <List.Item key={s}>{s}</List.Item>)}</List>
          <Group justify="flex-end"><Button variant="default" onClick={onClose}>{S.common.close}</Button></Group>
        </Stack>
      )}
    </Modal>
  )
}
