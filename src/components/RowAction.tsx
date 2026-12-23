import type { ReactNode } from "react"
import { Button } from "@mantine/core"

interface Props {
  children: ReactNode
  onClick?: () => void
  /** Only for actions that are hard to take back, such as restoring the whole system. */
  destructive?: boolean
  "aria-label"?: string
}

/** The one look for an action at the end of a table row, so people can tell it is clickable. It never shrinks, so a long message beside it cannot cut its label. */
export function RowAction({ children, onClick, destructive, "aria-label": ariaLabel }: Props) {
  return <Button size="xs" variant={destructive ? "light" : "default"} color={destructive ? "red" : undefined} aria-label={ariaLabel} onClick={onClick} style={{ flexShrink: 0 }}>{children}</Button>
}
