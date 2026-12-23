import { useEffect, useState } from "react"
import { Alert, Text } from "@mantine/core"
import { api, type ConflictAction } from "@/lib/api"

interface Props {
  /** `fans` on the Fans screen, `gameFiles` on the Games hub. */
  action: ConflictAction
  /** Given in stories and tests. When left out the notice asks the PC itself (nothing is shown in the browser). */
  warning?: string | null
}

/**
 * Says which other program is running that controls the same fans or game files, in the words the backend wrote.
 * Lathe only reads the list of running programs: it never closes or changes another program, and it shows nothing
 * when none of the known ones is running or when the list could not be read.
 */
export function ConflictNotice({ action, warning }: Props) {
  const [read, setRead] = useState<string | null>(null)
  useEffect(() => {
    if (warning !== undefined) return
    let alive = true
    api.getConflictWarning(action).then((w) => { if (alive) setRead(w) }).catch(() => {})
    return () => { alive = false }
  }, [action, warning])
  const text = warning === undefined ? read : warning
  if (!text) return null
  return (
    <Alert variant="light" color="yellow" title={action === "fans" ? "Another program may control your fans" : "A mod manager is running"}>
      <Text size="sm">{text}</Text>
    </Alert>
  )
}
