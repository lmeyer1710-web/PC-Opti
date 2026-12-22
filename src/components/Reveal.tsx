import { useEffect, useState, type CSSProperties, type ReactElement, type ReactNode } from "react"
import { Box, Transition, type MantineTransition } from "@mantine/core"
import { useMotion } from "@/lib/motion"

/** Rows past this position in a list are shown plain. */
const MAX_ANIMATED = 12

interface Props {
  /** Content, or a function that puts the animation styles on an element itself, such as a table row. */
  children: ReactNode | ((styles: CSSProperties) => ReactElement)
  transition?: MantineTransition
  /** Position in a list. Later items start a little after earlier ones, up to a quarter of a second in all. */
  index?: number
  duration?: number
}

/**
 * Fades its content in. With animations off it renders the content at once, so a result is never held back.
 * Only opacity and position change, so the page never reflows.
 */
export function Reveal({ children, transition = "fade-up", index = 0, duration = 220 }: Props) {
  const motion = useMotion()
  const [shown, setShown] = useState(!motion)
  useEffect(() => {
    if (!motion) { setShown(true); return }
    if (index >= MAX_ANIMATED) { setShown(true); return }
    const t = window.setTimeout(() => setShown(true), Math.min(index * 30, 250))
    return () => window.clearTimeout(t)
  }, [motion, index])
  // Long lists (the log can hold hundreds of rows) animate only their first rows; the rest appear at once.
  if (!motion || index >= MAX_ANIMATED) return <>{typeof children === "function" ? children({}) : children}</>
  return <Transition mounted={shown} transition={transition} duration={duration} timingFunction="ease-out">{(styles) => typeof children === "function" ? children(styles) : <Box style={styles}>{children}</Box>}</Transition>
}
