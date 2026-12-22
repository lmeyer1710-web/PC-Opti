import { describe, expect, it } from "vitest"
import { parseInline, parseMarkdown } from "./markdown"

describe("parseMarkdown", () => {
  it("reads headings, lists, paragraphs and code", () => {
    const b = parseMarkdown("## New\n\n- one\n- **two**\n\nSome `text` here\nsecond line\n\n1. a\n2. b\n\n```\ncode <b>\n```")
    expect(b[0]).toEqual({ kind: "heading", level: 2, inline: [{ text: "New" }] })
    expect(b[1]).toMatchObject({ kind: "list", ordered: false })
    expect((b[1] as { items: unknown[][] }).items[1]).toEqual([{ text: "two", bold: true }])
    expect(b[2]).toEqual({ kind: "paragraph", inline: [{ text: "Some " }, { text: "text", code: true }, { text: " here second line" }] })
    expect(b[3]).toMatchObject({ kind: "list", ordered: true })
    expect(b[4]).toEqual({ kind: "code", text: "code <b>" })
  })
  it("never produces markup: tags and comments are dropped, links keep their text", () => {
    const b = parseMarkdown("<!-- hidden -->\n<script>alert(1)</script>Hello [site](javascript:alert(1)) ![img](x.png)")
    const text = JSON.stringify(b)
    expect(text).not.toContain("script")
    expect(text).not.toContain("javascript")
    expect(text).not.toContain("hidden")
    expect(parseInline("[site](https://x.y) ok")).toEqual([{ text: "site ok" }])
  })
  it("keeps generic types inside code spans but still drops tags outside them", () => {
    const b = parseMarkdown("- Fixed `Vec<String>` parsing <b>now</b>")
    expect((b[0] as { items: unknown[][] }).items[0]).toEqual([{ text: "Fixed " }, { text: "Vec<String>", code: true }, { text: " parsing now" }])
  })
  it("copes with empty and odd input", () => {
    expect(parseMarkdown("")).toEqual([])
    expect(parseMarkdown("---")).toEqual([{ kind: "rule" }])
    expect(parseMarkdown("```\nunclosed").length).toBe(1)
    expect(parseMarkdown("line one\r\nline two")).toEqual([{ kind: "paragraph", inline: [{ text: "line one line two" }] }])
  })
})
