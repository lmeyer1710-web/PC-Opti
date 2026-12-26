import { useMemo, useState, type ReactNode } from "react"
import { Anchor, Group, List, Stack, Text, TextInput, Title } from "@mantine/core"
import { focusParam, go } from "@/lib/nav"
import { AppLogViewer } from "@/components/AppLogViewer"
import { SavedReportViewer } from "@/components/SavedReportViewer"
import { guideById, guides, search, type Block } from "@/lib/help"

/** Inline Markdown: **bold**, `code`, and links. A link to another guide opens it here; any other link is shown as its text only. */
function inline(text: string, open: (id: string) => void): ReactNode[] {
  const out: ReactNode[] = []
  const re = /(\*\*[^*]+\*\*|`[^`]+`|\[[^\]]*\]\([^)]*\))/g
  let last = 0
  let n = 0
  for (const m of text.matchAll(re)) {
    const i = m.index ?? 0
    if (i > last) out.push(text.slice(last, i))
    const tok = m[0]
    if (tok.startsWith("**")) out.push(<b key={n++}>{tok.slice(2, -2)}</b>)
    else if (tok.startsWith("`")) out.push(<code key={n++}>{tok.slice(1, -1)}</code>)
    else {
      const [, label, target] = /\[([^\]]*)\]\(([^)]*)\)/.exec(tok) ?? []
      const id = /^([a-z0-9-]+)\.md(#.*)?$/.exec(target ?? "")?.[1]
      if (id && guideById(id)) out.push(<Anchor key={n++} component="button" type="button" size="sm" onClick={() => open(id)}>{label}</Anchor>)
      else out.push(label ?? "")
    }
    last = i + tok.length
  }
  if (last < text.length) out.push(text.slice(last))
  return out
}

function Blocks({ blocks, open }: { blocks: Block[]; open: (id: string) => void }) {
  return (
    <Stack gap="xs">
      {blocks.map((b, i) =>
        b.t === "h" ? <Title key={i} order={(Math.min(b.level + 1, 4)) as 2 | 3 | 4}>{b.text}</Title>
        : b.t === "p" ? <Text key={i} size="sm">{inline(b.text, open)}</Text>
        : <List key={i} size="sm" spacing={4}>{b.items.map((it, j) => <List.Item key={j}>{inline(it, open)}</List.Item>)}</List>,
      )}
      <SavedReportViewer />
      <AppLogViewer />
    </Stack>
  )
}

/** Help that works with no network: the guides ship inside the app. Search looks through every guide; a guide opens in place. */
export function HelpScreen() {
  const [query, setQuery] = useState("")
  const [openId, setOpenId] = useState<string | null>(() => guideById(focusParam())?.id ?? null)
  const hits = useMemo(() => search(query), [query])
  const open = (id: string) => { setOpenId(id); setQuery(""); go("help", id) }
  const guide = guideById(openId)
  return (
    <Stack gap="md" maw={760}>
      <Title order={1}>Help</Title>
      <Text size="sm" c="dimmed">These guides are inside Lathe, so they work without a network.</Text>
      <TextInput aria-label="Search the guides" placeholder="Search the guides" value={query} onChange={(e) => setQuery(e.currentTarget.value)} />
      {query.trim() ? (
        hits.length ? (
          <Stack gap="xs">
            {hits.map((h) => (
              <Stack key={`${h.guide}:${h.heading}`} gap={0}>
                <Anchor component="button" type="button" size="sm" ta="left" onClick={() => open(h.guide)}>{h.guideTitle}: {h.heading}</Anchor>
                <Text size="xs" c="dimmed">{h.snippet}</Text>
              </Stack>
            ))}
          </Stack>
        ) : <Text size="sm">Nothing in the guides matches that. Try one word, or read a guide below.</Text>
      ) : guide ? (
        <Stack gap="sm">
          <Group>
            <Anchor component="button" type="button" size="sm" onClick={() => { setOpenId(null); go("help") }}>All guides</Anchor>
          </Group>
          <Blocks blocks={guide.blocks} open={open} />
        </Stack>
      ) : (
        <List size="sm" spacing={4} listStyleType="none">
          {guides.map((g) => <List.Item key={g.id}><Anchor component="button" type="button" size="sm" onClick={() => open(g.id)}>{g.title}</Anchor></List.Item>)}
        </List>
      )}
      <SavedReportViewer />
      <AppLogViewer />
    </Stack>
  )
}
