import { readdirSync, readFileSync, writeFileSync } from "node:fs"
import { join } from "node:path"
import { describe, expect, it } from "vitest"
import baseline from "@/lib/strings.baseline.json"

const DIRS = ["src/screens", "src/components"]
const PROPS = /\b(?:title|label|placeholder|aria-label|description|message)="([^"]*[A-Za-z]{3,}[^"]*)"/g
const TEXT = /(?<![=\-])>([^<>{}]*[A-Za-z]{3,}[^<>{}]*)</g

/** Code caught between a `>` and a `<` that is not a text node: a TypeScript type argument (`useState<T>(…)`) or a
 *  comparison (`i > last) … out.push(<b>`). JSX text never starts with a bracket or holds statements. */
const CODE = /^[()]|\b(?:const|let)\s|\breturn$|\bif \(|===|!==|&&|\|\||\.push\(|\)\s*:|\?\s*\(/

/** Pieces of hardcoded wording in one source file: text between tags, and words in label-like props. */
export function hardcoded(source: string): string[] {
  const code = source.replace(/\/\*[\s\S]*?\*\//g, "").replace(/^\s*\/\/.*$/gm, "")
  const found: string[] = []
  for (const m of code.matchAll(TEXT)) if (m[1].trim() && !CODE.test(m[1].trim())) found.push(m[1].trim())
  for (const m of code.matchAll(PROPS)) found.push(m[1])
  return found
}

function files(): string[] {
  return DIRS.flatMap((d) => readdirSync(d).filter((f) => f.endsWith(".tsx") && !/\.(test|stories)\.tsx$/.test(f)).map((f) => join(d, f).replaceAll("\\", "/")))
}

describe("UI string catalog", () => {
  it("finds text between tags and in label props, and ignores comments and arrow functions", () => {
    expect(hardcoded('<Text>Hello there</Text>')).toEqual(["Hello there"])
    expect(hardcoded('<Button title="Close it" onClick={() => go()}>{S.common.close}</Button>')).toEqual(["Close it"])
    expect(hardcoded("// <b>comment words</b>\n/* <i>more words</i> */\nconst x = () => 1")).toEqual([])
    expect(hardcoded("const [names, setNames] = useState<string[]>([])\n  const [view, setView] = useState<View>(null)")).toEqual([])
    expect(hardcoded("if (i > last) out.push(text.slice(last, i))\n    out.push(<b>{x}</b>)")).toEqual([])
    expect(hardcoded("<Text>Failed</Text>\n  if (!report) return <Text>Loading</Text>")).toEqual(["Failed", "Loading"])
    expect(hardcoded("<p>Still caught (with brackets inside)</p>")).toEqual(["Still caught (with brackets inside)"])
  })

  it("no screen or component gains hardcoded text; move wording to src/lib/strings.ts and lower the baseline", () => {
    const counts: Record<string, number> = {}
    for (const f of files()) {
      const n = hardcoded(readFileSync(f, "utf8")).length
      if (n > 0) counts[f] = n
    }
    if (process.env.UPDATE_STRING_BASELINE) {
      writeFileSync("src/lib/strings.baseline.json", JSON.stringify(counts, Object.keys(counts).sort(), 2) + "\n")
      return
    }
    const base = baseline as Record<string, number>
    const grew = Object.entries(counts).filter(([f, n]) => n > (base[f] ?? 0)).map(([f, n]) => `${f}: ${n} pieces of text, baseline ${base[f] ?? 0}`)
    expect(grew, "new hardcoded text: add it to the catalog in src/lib/strings.ts and use S.… instead").toEqual([])
    const shrunk = Object.entries(base).filter(([f, n]) => (counts[f] ?? 0) < n).map(([f, n]) => `${f}: ${counts[f] ?? 0}, baseline ${n}`)
    expect(shrunk, "text was moved to the catalog: run UPDATE_STRING_BASELINE=1 npx vitest run src/lib/strings.test.tsx to lower the baseline").toEqual([])
  })
})
