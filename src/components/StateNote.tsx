import type { ReactNode } from "react"
import { Text } from "@mantine/core"
import { availabilityText, type Availability } from "@/lib/availability"

type Props =
  | { kind: "loading"; children?: ReactNode }
  | { kind: "empty" | "error"; children: ReactNode }
  | { kind: "availability"; value: Availability }

/**
 * The one way a screen says "nothing here yet", "still reading", "could not read" or an availability state.
 * Plain dimmed words, never red and never a score: none of these is a verdict about the PC. Loading is announced
 * politely to screen readers; an error is announced as it appears.
 */
export function StateNote(p: Props) {
  if (p.kind === "availability") return <Text size="sm" c="dimmed">{availabilityText(p.value)}</Text>
  if (p.kind === "loading") return <Text size="sm" c="dimmed" role="status">{p.children ?? "Reading..."}</Text>
  if (p.kind === "error") return <Text size="sm" c="dimmed" role="alert">{p.children}</Text>
  return <Text size="sm" c="dimmed">{p.children}</Text>
}
