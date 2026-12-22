/**
 * A small Markdown reader for GitHub release notes. It returns plain data (never HTML), and the
 * screen renders that data as Mantine components, so nothing from GitHub is ever injected as markup.
 * Handles headings, paragraphs, bullet and numbered lists, code blocks, rules, **bold**, `code`
 * and [links](url). Links and images keep only their text. Raw HTML tags and comments are removed.
 */
export type Inline = { text: string; bold?: boolean; code?: boolean }
export type Block =
  | { kind: "heading"; level: 1 | 2 | 3; inline: Inline[] }
  | { kind: "paragraph"; inline: Inline[] }
  | { kind: "list"; ordered: boolean; items: Inline[][] }
  | { kind: "code"; text: string }
  | { kind: "rule" }

const stripComments = (s: string) => s.replace(/<!--[\s\S]*?-->/g, "")
// Tags are removed everywhere except inside `code spans`, so `Vec<String>` keeps its type.
const stripTags = (s: string) =>
  s.split(/(`[^`]*`)/).map((part, i) => (i % 2 ? part : part.replace(/<\/?[a-zA-Z][^>]*>/g, ""))).join("")

export function parseInline(raw: string): Inline[] {
  const s = raw.replace(/!\[([^\]]*)\]\([^)]*\)/g, "$1").replace(/\[([^\]]+)\]\([^)]*\)/g, "$1")
  const out: Inline[] = []
  const re = /(`[^`]+`|\*\*[^*]+\*\*|__[^_]+__)/g
  let last = 0
  for (const m of s.matchAll(re)) {
    if (m.index > last) out.push({ text: s.slice(last, m.index) })
    const t = m[0]
    out.push(t.startsWith("`") ? { text: t.slice(1, -1), code: true } : { text: t.slice(2, -2), bold: true })
    last = m.index + t.length
  }
  if (last < s.length) out.push({ text: s.slice(last) })
  return out.filter((i) => i.text)
}

export function parseMarkdown(source: string): Block[] {
  const lines = stripComments(source.replace(/\r\n?/g, "\n")).split("\n")
  const blocks: Block[] = []
  let para: string[] = []
  let list: { ordered: boolean; items: string[] } | null = null
  const flushPara = () => { if (para.length) blocks.push({ kind: "paragraph", inline: parseInline(para.join(" ")) }); para = [] }
  const flushList = () => { if (list) blocks.push({ kind: "list", ordered: list.ordered, items: list.items.map(parseInline) }); list = null }
  for (let i = 0; i < lines.length; i++) {
    if (/^\s*(```|~~~)/.test(lines[i])) {
      flushPara(); flushList()
      const code: string[] = []
      for (i++; i < lines.length && !/^\s*(```|~~~)/.test(lines[i]); i++) code.push(lines[i])
      blocks.push({ kind: "code", text: code.join("\n") })
      continue
    }
    const line = stripTags(lines[i])
    const h = /^\s{0,3}(#{1,6})\s+(.*?)\s*#*\s*$/.exec(line)
    const li = /^\s*(?:([-*+])|(\d+)[.)])\s+(.*)$/.exec(line)
    if (h) { flushPara(); flushList(); blocks.push({ kind: "heading", level: Math.min(h[1].length, 3) as 1 | 2 | 3, inline: parseInline(h[2]) }) }
    else if (/^\s*([-*_])(\s*\1){2,}\s*$/.test(line)) { flushPara(); flushList(); blocks.push({ kind: "rule" }) }
    else if (li) {
      flushPara()
      const ordered = li[2] !== undefined
      if (list && list.ordered !== ordered) flushList()
      if (!list) list = { ordered, items: [] }
      list.items.push(li[3])
    } else if (!line.trim()) { flushPara(); flushList() }
    else if (list && /^\s{2,}\S/.test(line)) list.items[list.items.length - 1] += " " + line.trim() // a wrapped list item
    else { flushList(); para.push(line.trim()) }
  }
  flushPara(); flushList()
  return blocks
}
