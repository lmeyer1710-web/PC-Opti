import { describe, expect, it } from "vitest"
import { GUIDE_IDS, guideById, guides, parse, plain, search, type Guide } from "@/lib/help"

const sample: Guide = {
  id: "demo",
  title: "Demo",
  blocks: parse("# Demo\n\nIntro words.\n\n## Restore points\nA restore point is a Windows snapshot.\nSee [Undo](undo-and-restore.md).\n\n- first **bold** item\n- second item\n\n## Other\nNothing about snapshots here: baseline.\n"),
}

describe("help guides", () => {
  it("parses headings, paragraphs and lists, joining wrapped lines", () => {
    expect(sample.blocks[0]).toEqual({ t: "h", level: 1, text: "Demo" })
    expect(sample.blocks.find((b) => b.t === "ul")).toEqual({ t: "ul", items: ["first **bold** item", "second item"] })
    const p = sample.blocks.find((b) => b.t === "p" && b.text.includes("snapshot"))
    expect(p && p.t === "p" && p.text).toBe("A restore point is a Windows snapshot. See [Undo](undo-and-restore.md).")
  })

  it("drops link targets, bold and code marks for searching", () => {
    expect(plain("See [Undo](undo-and-restore.md) for **more** with `code`")).toBe("See Undo for more with code")
  })

  it("finds a section when every word is in it, ranks heading matches first, and says nothing for an empty query", () => {
    const hits = search("restore point", [sample])
    expect(hits[0].heading).toBe("Restore points")
    expect(hits[0].guideTitle).toBe("Demo")
    expect(search("snapshot", [sample]).map((h) => h.heading)).toEqual(["Restore points", "Other"])
    expect(search("   ", [sample])).toEqual([])
    expect(search("zzzz", [sample])).toEqual([])
  })

  it("ships only the listed guides, each with a title, and never the engineer-only copy file", () => {
    expect(guides.length).toBeGreaterThan(0)
    for (const g of guides) {
      expect((GUIDE_IDS as readonly string[]).includes(g.id)).toBe(true)
      expect(g.title.length).toBeGreaterThan(0)
    }
    expect(guideById("in-app-help")).toBeUndefined()
    expect(guideById("special-projects")).toBeUndefined()
  })
})
