import { useEffect, useState } from "react"
import { Box, Button, Checkbox, Group, Modal, Progress, ScrollArea, Stack, Text } from "@mantine/core"
import { ChangeList } from "@/components/ChangeList"
import type { Change } from "@/lib/api"

export interface ConfirmOptions {
  createRestorePoint: boolean
  onProgress: (done: number, total: number, label: string) => void
}

interface Props {
  opened: boolean
  onClose: () => void
  title: string
  description?: string
  changes: Change[]
  confirmLabel: string
  onConfirm: (opts: ConfirmOptions) => Promise<void>
  /** Off for actions that write nothing, like restarting into the BIOS. */
  restorePointOption?: boolean
  danger?: boolean
}

/** Shown before anything touches the registry, a service or the boot: lists every change. */
export function ChangeDialog({ opened, onClose, title, description, changes, confirmLabel, onConfirm, restorePointOption = true, danger }: Props) {
  const [restorePoint, setRestorePoint] = useState(true)
  const [progress, setProgress] = useState<{ done: number; total: number; label: string } | null>(null)
  useEffect(() => { if (opened) { setRestorePoint(true); setProgress(null) } }, [opened])

  const run = async () => {
    setProgress({ done: 0, total: 1, label: "Starting" })
    await onConfirm({ createRestorePoint: restorePointOption && restorePoint, onProgress: (done, total, label) => setProgress({ done, total, label }) })
    setProgress(null)
    onClose()
  }

  return (
    <Modal opened={opened} onClose={() => !progress && onClose()} title={<Text fw={600}>{title}</Text>} closeOnClickOutside={!progress} withCloseButton={!progress}>
      <Stack gap="md">
        {description && <Text size="sm" c="dimmed">{description}</Text>}
        {changes.length > 0 && <ScrollArea.Autosize mah={300}><ChangeList changes={changes} /></ScrollArea.Autosize>}
        {progress && (
          <Stack gap={4}>
            <Group justify="space-between"><Text size="sm" c="dimmed">{progress.label}</Text><Text size="sm" c="dimmed">{progress.done} / {progress.total}</Text></Group>
            <Progress value={(progress.done / Math.max(1, progress.total)) * 100} size="sm" />
          </Stack>
        )}
        <Group justify="space-between">
          {restorePointOption ? (
            <Checkbox label="Create restore point first" checked={restorePoint} onChange={(e) => setRestorePoint(e.currentTarget.checked)} disabled={!!progress} />
          ) : <Box />}
          <Group gap="sm">
            <Button variant="default" onClick={onClose} disabled={!!progress}>Cancel</Button>
            <Button color={danger ? "red" : undefined} onClick={run} loading={!!progress}>{confirmLabel}</Button>
          </Group>
        </Group>
      </Stack>
    </Modal>
  )
}
