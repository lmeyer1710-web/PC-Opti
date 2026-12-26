/** The guides Lathe carries inside the app, so Help works offline. Only these files are bundled, in this order. */
export const GUIDE_IDS = ["faq", "glossary", "navigation", "scan", "scan-checks", "timeline", "undo-and-restore", "what-lathe-never-does", "benchmarks", "game-upgrades", "radar"] as const

const raw = import.meta.glob("../../docs/guide/*.md", { query: "?raw", import: "default", eager: true }) as Record<string, string>

export type Block =
  | { t: "h"; level: 1 | 2 | 3; text: string }
  | { t: "p"; text: string }
  | { t: "ul"; items: string[] }

export interface Guide { id: string; title: string; blocks: Block[] }
export interface Hit { guide: string; guideTitle: string; heading: string; snippet: string }

/** Markdown reduced to what the guides use: headings, paragraphs and bullet lists. Tables, images and HTML are shown as plain text, never run. */
export function parse(md: string): Block[] {
  const out: Block[] = []
  let para: string[] = []
  let list: string[] | null = null
  const flush = () => {
    if (para.length) out.push({ t: "p", text: para.join(" ") })
    para = []
    if (list) out.push({ t: "ul", items: list })
    list = null
  }
  for (const line of md.split(/\r?\n/)) {
    const h = /^(#{1,3})\s+(.*)$/.exec(line)
    const li = /^\s*[-*]\s+(.*)$/.exec(line)
    if (h) { flush(); out.push({ t: "h", level: h[1].length as 1 | 2 | 3, text: h[2].trim() }) }
    else if (li) { if (para.length) { out.push({ t: "p", text: para.join(" ") }); para = [] } list = [...(list ?? []), li[1].trim()] }
    else if (!line.trim()) flush()
    else { if (list) { out.push({ t: "ul", items: list }); list = null } para.push(line.trim()) }
  }
  flush()
  return out
}

const titleOf = (blocks: Block[], fallback: string) => {
  const h = blocks.find((b) => b.t === "h")
  return h && h.t === "h" ? h.text : fallback
}

export const guides: Guide[] = GUIDE_IDS.flatMap((id) => {
  const md = raw[`../../docs/guide/${id}.md`]
  if (typeof md !== "string") return []
  const blocks = parse(md)
  return [{ id, title: titleOf(blocks, id), blocks }]
})

export const guideById = (id: string | null | undefined): Guide | undefined => guides.find((g) => g.id === id)

/** Plain text of inline Markdown: link targets, bold and code marks are dropped. */
export const plain = (s: string) => s.replace(/\[([^\]]*)\]\([^)]*\)/g, "$1").replace(/\*\*([^*]*)\*\*/g, "$1").replace(/`([^`]*)`/g, "$1")

/** Sections of a guide: each heading with the text under it. */
function sections(g: Guide): { heading: string; text: string }[] {
  const out: { heading: string; text: string }[] = []
  let cur = { heading: g.title, text: "" }
  for (const b of g.blocks) {
    if (b.t === "h") { if (cur.text) out.push(cur); cur = { heading: plain(b.text), text: "" } }
    else cur.text += (b.t === "p" ? plain(b.text) : b.items.map(plain).join(" ")) + " "
  }
  if (cur.text) out.push(cur)
  return out
}

/** Every word of the query must appear in the section (case ignored). A heading match ranks first. At most 20 hits. */
export function search(query: string, from: Guide[] = guides): Hit[] {
  const words = query.toLowerCase().split(/\s+/).filter((w) => w.length > 0)
  if (!words.length) return []
  const hits: (Hit & { rank: number })[] = []
  for (const g of from) {
    for (const s of sections(g)) {
      const hay = `${s.heading} ${s.text}`.toLowerCase()
      if (!words.every((w) => hay.includes(w))) continue
      const inHeading = words.every((w) => s.heading.toLowerCase().includes(w))
      const first = hay.indexOf(words[0])
      const start = Math.max(0, first - s.heading.length - 1 - 40)
      const body = s.text.trim()
      hits.push({ guide: g.id, guideTitle: g.title, heading: s.heading, snippet: body.length > 140 ? `${body.slice(Math.max(0, start), Math.max(0, start) + 140).trim()}…` : body, rank: inHeading ? 0 : 1 })
    }
  }
  return hits.sort((a, b) => a.rank - b.rank).slice(0, 20).map(({ rank: _r, ...h }) => h)
}
