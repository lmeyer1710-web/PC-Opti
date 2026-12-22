import { Code, List, Stack, Text, Divider } from "@mantine/core"
import { parseMarkdown, type Inline } from "@/lib/markdown"

const inline = (parts: Inline[]) =>
  parts.map((p, i) => (p.code ? <Code key={i}>{p.text}</Code> : <Text key={i} span inherit fw={p.bold ? 600 : undefined}>{p.text}</Text>))

/** GitHub release notes (Markdown) drawn with Mantine components. Text only: nothing is injected as HTML. */
export function ReleaseNotes({ markdown }: { markdown: string }) {
  return (
    <Stack gap="sm">
      {parseMarkdown(markdown).map((b, i) => {
        if (b.kind === "heading") return <Text key={i} fw={600} size={b.level === 1 ? "lg" : "md"} mt={i ? "xs" : 0}>{inline(b.inline)}</Text>
        if (b.kind === "paragraph") return <Text key={i} size="sm">{inline(b.inline)}</Text>
        if (b.kind === "rule") return <Divider key={i} />
        if (b.kind === "code") return <Code key={i} block>{b.text}</Code>
        return (
          <List key={i} type={b.ordered ? "ordered" : "unordered"} size="sm" spacing={4}>
            {b.items.map((it, j) => <List.Item key={j}>{inline(it)}</List.Item>)}
          </List>
        )
      })}
    </Stack>
  )
}
