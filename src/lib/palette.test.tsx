import { describe, expect, it } from "vitest"
import { describeResult, paletteItems, searchPalette, SCREENS } from "@/lib/palette"

const items = paletteItems({
  games: [
    { id: "steam:1", name: "Half-Life 2", store: "Steam" },
    { id: "manual:a", name: "Healing Hearts" },
    { id: "steam:2", name: "Fan Simulator" },
  ],
  actions: [
    { id: "flush-dns", title: "Clear the DNS cache", does: "Empties Windows' list of recently looked-up website addresses." },
    { id: "restart-explorer", title: "Restart Windows Explorer", does: "Closes and reopens the taskbar." },
  ],
})
const labels = (q: string) => searchPalette(items, q).map((i) => i.label)

describe("command palette search", () => {
  it("lists every screen, every game and every action, with unique ids", () => {
    expect(items).toHaveLength(SCREENS.length + 3 + 2)
    expect(new Set(items.map((i) => i.id)).size).toBe(items.length)
  })

  it("lists the screens first, in order, when nothing is typed", () => {
    expect(searchPalette(items, "   ", 3).map((i) => i.label)).toEqual(["Overview", "Health check", "Optimize"])
  })

  it("puts a label that starts with the words ahead of one that only contains them", () => {
    expect(labels("he")[0]).toBe("Health check")
    expect(labels("heal")).toEqual(["Health check", "Healing Hearts"])
    expect(labels("half")[0]).toBe("Half-Life 2")
  })

  it("matches every typed word, in any order, and hints and keywords find things too", () => {
    expect(labels("explorer restart")).toEqual(["Restart Windows Explorer"])
    expect(labels("dlss")).toEqual(["Game upgrades"])
    expect(labels("undo")[0]).toBe("Restore and log")
    expect(labels("taskbar")).toEqual(["Restart Windows Explorer"])
  })

  it("ignores case, accents and punctuation, and returns nothing for a miss", () => {
    expect(labels("HALF-LIFE")[0]).toBe("Half-Life 2")
    expect(labels("wi fi")).toEqual(["Wi-Fi radar"])
    expect(labels("zzzzqq")).toEqual([])
  })

  it("breaks ties with screens before games before actions and honours the limit", () => {
    const tie = paletteItems({ games: [{ id: "g", name: "Settings Quest" }], actions: [{ id: "a", title: "Settings helper", does: "x" }] })
    expect(searchPalette(tie, "settings", 3).map((i) => i.label)).toEqual(["Settings", "Settings Quest", "Settings helper"])
    expect(searchPalette(items, "e", 2)).toHaveLength(2)
  })

  it("describes a result for a screen reader in words", () => {
    expect(describeResult(items.find((i) => i.id === "screen:health")!)).toBe("Health check, Scan this PC, screen")
    expect(describeResult(items.find((i) => i.id === "game:steam:1")!)).toBe("Half-Life 2, Game, Steam, game")
    expect(describeResult(items.find((i) => i.id === "action:flush-dns")!)).toMatch(/, action$/)
  })
})
