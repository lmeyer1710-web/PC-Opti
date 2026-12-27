import { Component, type ErrorInfo, type ReactNode } from "react"
import { Alert, Button, Text } from "@mantine/core"
import { S } from "@/lib/strings"

interface Props {
  /** What failed, in the person's words: "Health check", "Drive card". */
  what: string
  children: ReactNode
}

interface State {
  error: Error | null
}

/** The reason in one plain line: no stack, no file paths, and not longer than a sentence. */
export function reasonOf(error: unknown): string {
  const raw = error instanceof Error ? error.message : typeof error === "string" ? error : ""
  const clean = raw
    .replace(/[A-Za-z]:\\[^\s'"]*/g, "a file")
    .replace(/(?:\/[\w.@-]+){2,}/g, "a file")
    .replace(/\s+/g, " ")
    .trim()
  if (!clean) return "No reason was given."
  return clean.length > 160 ? `${clean.slice(0, 157)}...` : clean
}

/**
 * A failure while drawing one part of a screen shows "this part failed" with the reason, and the rest of the app
 * keeps working. Nothing is changed on the PC by catching it, and "Try again" only draws the part again.
 */
export class ErrorBoundary extends Component<Props, State> {
  state: State = { error: null }

  static getDerivedStateFromError(error: Error): State {
    return { error }
  }

  componentDidCatch(error: Error, info: ErrorInfo) {
    console.error(`${this.props.what} failed to draw`, error, info.componentStack)
  }

  render() {
    if (!this.state.error) return this.props.children
    return (
      <Alert role="alert" color="red" variant="light" title={`${this.props.what}: this part failed`}>
        <Text size="sm">{reasonOf(this.state.error)}</Text>
        <Text size="sm" c="dimmed" mt={4}>{S.errorBoundary.theRestOfLathe}</Text>
        <Button size="xs" variant="default" mt="sm" onClick={() => this.setState({ error: null })}>{S.errorBoundary.tryAgain}</Button>
      </Alert>
    )
  }
}
