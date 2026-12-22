import { describe, expect, it } from "vitest"
import type { Game, HealthFinding, SystemScore, UpdateStatus } from "@/lib/api"
import { homeStatus, needsLook, recentGames } from "./home"

const f = (id: string, severity: HealthFinding["severity"]): HealthFinding => ({ id, area: "Windows", check: id, severity, detail: `${id} detail`, fix: "", })
const upd = (over: Partial<UpdateStatus> = {}): UpdateStatus => ({ current: "0.8.0", autoInstall: false, state: "available", latest: "v0.9.0", message: "", canInstall: true, ...over })
const score = (factors: SystemScore["factors"]): SystemScore => ({ score: 52, reason: "", factors })

describe("needsLook", () => {
  it("lists problems first, then a ready update, then warnings, and drops fine findings", () => {
    const items = needsLook([f("a", "warn"), f("b", "problem"), f("c", "ok"), f("d", "info")], upd())
    expect(items.map((i) => i.id)).toEqual(["b", "update", "a"])
    expect(items.map((i) => i.level)).toEqual(["problem", "warn", "warn"])
    expect(items[1].text).toBe("Update 0.9.0 is ready")
  })
  it("says nothing about an update that is not ready", () => {
    for (const state of ["idle", "checking", "upToDate", "installing", "error"] as const) expect(needsLook([], upd({ state }))).toEqual([])
    expect(needsLook([], null)).toEqual([])
    expect(needsLook([], upd({ latest: null }))).toEqual([])
  })
  it("sends a finding to its place in Health check", () => {
    expect(needsLook([f("refresh", "warn")], null)[0]).toMatchObject({ screen: "health", focus: "refresh", action: "View" })
  })
})

describe("homeStatus", () => {
  it("counts the things worth a look, not the update", () => {
    const items = needsLook([f("a", "warn"), f("b", "problem")], upd())
    expect(homeStatus(items, null).sentence).toBe("Two things are worth a look.")
    expect(homeStatus(needsLook([f("a", "warn")], null), null).sentence).toBe("One thing is worth a look.")
    expect(homeStatus([], null).sentence).toBe("Nothing needs fixing right now.")
    expect(homeStatus(needsLook([], upd()), null).sentence).toBe("Nothing needs fixing right now.")
  })
  it("never says fine when nothing was checked, and offers a check", () => {
    const s = homeStatus([], score([{ label: "Drivers", points: 15, max: 15 }]), false)
    expect(s.sentence).toBe("Nothing has been checked yet.")
    expect(s.primary).toMatchObject({ label: "Run health check", screen: "health" })
  })
  it("picks the one best action from the score", () => {
    const withFinding = score([{ label: "Refresh rate", points: 0, max: 20, findingId: "refresh" }, { label: "Memory speed", points: 10, max: 20 }])
    expect(homeStatus([], withFinding)).toMatchObject({ detail: "Biggest gain: refresh rate (+20)", primary: { label: "Fix in Health check", screen: "health", focus: "refresh" } })
    const tweaksOnly = score([{ label: "Recommended tweaks", points: 5, max: 15 }])
    expect(homeStatus([], tweaksOnly).primary).toMatchObject({ label: "Open Optimizations", screen: "optimizations" })
    const perfect = score([{ label: "Drivers", points: 15, max: 15 }])
    expect(homeStatus([], perfect)).toMatchObject({ detail: null, primary: { label: "Run health check", screen: "health" } })
    expect(homeStatus([], null).primary.label).toBe("Run health check")
  })
})

describe("recentGames", () => {
  const g = (name: string, lastPlayed: string) => ({ id: name, name, store: "Steam", exe: "", lastPlayed, profileActive: false, profile: {} }) as unknown as Game
  it("shows the most recently played first, undated last, at most four", () => {
    const out = recentGames([g("B", ""), g("A", "2026-12-01 10:00"), g("C", "2026-12-20 10:00"), g("D", ""), g("E", "2026-12-10 10:00")])
    expect(out.map((x) => x.name)).toEqual(["C", "E", "A", "B"])
  })
})
