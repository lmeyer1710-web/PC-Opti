import { useEffect, useState } from "react"
import { Alert, List, Text } from "@mantine/core"
import { api } from "@/lib/api"
import type { PendingRestart } from "@/lib/restart"

interface Props {
  /** Given in stories and tests. When left out the notice asks the PC itself (nothing is shown in the browser). */
  restart?: PendingRestart | null
}

/**
 * Shown before a benchmark or a change: Windows is waiting for a restart, so numbers taken now may not be fair.
 * It only informs. Nothing here restarts the PC, and it shows nothing when no restart is waiting.
 */
export function PendingRestartNotice({ restart }: Props) {
  const [read, setRead] = useState<PendingRestart | null>(null)
  useEffect(() => {
    if (restart !== undefined) return
    let alive = true
    api.getPendingRestart().then((r) => { if (alive) setRead(r) }).catch(() => {})
    return () => { alive = false }
  }, [restart])
  const r = restart === undefined ? read : restart
  if (!r || !r.notice) return null
  const unknown = r.pending === null
  return (
    <Alert variant="light" color={unknown ? "gray" : "yellow"} title={unknown ? "Restart status unknown" : "Restart first for a fair result"}>
      <Text size="sm">{r.notice}</Text>
      {r.reasons.length > 0 && <List size="sm" mt={6}>{r.reasons.map((x) => <List.Item key={x}>{x}</List.Item>)}</List>}
    </Alert>
  )
}
