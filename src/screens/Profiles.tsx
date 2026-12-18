import { useEffect, useState } from "react"
import { Button } from "@/components/ui/button"
import { Card } from "@/components/ui/card"
import { Switch } from "@/components/ui/switch"
import { Tabs, TabsContent, TabsList, TabsTrigger } from "@/components/ui/tabs"
import { api, type Game, type GameProfile } from "@/lib/api"
import { RuledFill } from "@/components/RuledFill"
import { cn } from "@/lib/utils"

const groups: { key: keyof GameProfile; label: string }[] = [
  { key: "sessionTweaks", label: "Session tweaks" },
  { key: "nvidia", label: "NVIDIA" },
  { key: "cpu", label: "CPU" },
]

const help: Record<string, string> = {
  "Performance power plan while playing": "Switches to Ultimate Performance at launch, back when you quit",
  "Close browsers and launchers": "Closes Chrome, Edge and launchers; reopens them afterwards",
  "Calm background apps that hog the CPU": "Lowers the priority of anything using over 10% CPU",
  "Pause Windows Update": "Holds downloads until the game exits",
  "Low Latency Mode: On": "Driver setting for this game only",
  "Prefer maximum performance": "Keeps GPU clocks up for this game",
  "FPS cap at 141": "Stays inside a 144 Hz G-SYNC range",
  "Game priority: Above normal": "Safer than High; leaves room for audio and input",
  "Pin to cache CCD": "Only for dual-CCD X3D CPUs",
}

export function Profiles() {
  const [games, setGames] = useState<Game[]>([])
  const [sel, setSel] = useState<string>("cp2077")
  const [draft, setDraft] = useState<GameProfile | null>(null)

  useEffect(() => { api.getGames().then((g) => { setGames(g); setDraft(structuredClone(g[0].profile)) }) }, [])
  const game = games.find((g) => g.id === sel)

  const pick = (g: Game) => { setSel(g.id); setDraft(structuredClone(g.profile)) }
  const set = (group: keyof GameProfile, name: string, v: boolean) =>
    setDraft((d) => (d ? { ...d, [group]: { ...d[group], [name]: v } } : d))
  const save = async () => { if (game && draft) { await api.saveProfile(game.id, draft); setGames(await api.getGames()) } }

  return (
    <Card className="grid grid-cols-[320px_1fr]">
      <div className="flex flex-col border-r border-seam">
        <div className="grid h-12 grid-cols-[1fr_auto] items-center border-b border-seam px-4"><span className="caption">Detected games · {games.length}</span><span className="caption">Last played</span></div>
        <ul>
          {games.map((g) => (
            <li key={g.id}>
              <button
                onClick={() => pick(g)}
                aria-current={g.id === sel}
                className={cn(
                  "relative grid h-11 w-full grid-cols-[20px_1fr_auto] items-center border-b border-seam px-4 text-left transition-colors hover:bg-panel-raised",
                  g.id === sel && "bg-panel-raised before:absolute before:inset-y-0 before:left-0 before:w-0.5 before:bg-cyan"
                )}
              >
                <span aria-label={g.profileActive ? "Profile active" : undefined} className={cn("size-1.5 circle", g.profileActive ? "bg-cyan" : "bg-seam-strong")} />
                <span className="truncate text-fg">{g.name} <span className="text-fg-dim">· {g.store}</span></span>
                <span className="text-fg-muted">{g.lastPlayed.slice(5, 10)}</span>
              </button>
            </li>
          ))}
        </ul>
        <RuledFill row={44} />
      </div>

      <div className="flex min-w-0 flex-col">
        <div className="flex h-12 items-stretch border-b border-seam">
          <div className="flex items-baseline gap-3 self-center px-4">
            <span className="text-title font-semibold">{game?.name}</span>
            <span className="text-fg-muted">{game?.exe}</span>
          </div>
          <Button variant="primary" size="band" className="ml-auto" onClick={save}>Save profile</Button>
        </div>
        {draft && (
          <Tabs defaultValue="sessionTweaks" className="min-h-0 flex-1">
            <TabsList>
              {groups.map((g) => <TabsTrigger key={g.key} value={g.key}>{g.label}</TabsTrigger>)}
            </TabsList>
            {groups.map((grp) => (
              <TabsContent key={grp.key} value={grp.key} className="flex flex-col data-[state=inactive]:hidden">
                <ul>
                  {Object.entries(draft[grp.key]).map(([name, on]) => {
                    const id = `${grp.key}-${name}`
                    const na = name === "Pin to cache CCD"
                    return (
                      <li key={name} className="grid min-h-[44px] grid-cols-[minmax(0,2fr)_minmax(0,3fr)_64px] items-stretch border-b border-seam [&>*]:py-2">
                        <label htmlFor={id} className={cn("flex items-center border-r border-seam px-4", na ? "text-fg-dim" : "text-fg")}>{name}</label>
                        <span className={cn("flex items-center border-r border-seam px-4", na ? "text-fg-dim" : "text-fg-muted")}>{na ? "Not available: the 7800X3D has a single CCD" : help[name]}</span>
                        <span className="flex items-center justify-center"><Switch id={id} checked={on && !na} disabled={na} onCheckedChange={(v) => set(grp.key, name, v)} /></span>
                      </li>
                    )
                  })}
                </ul>
                <RuledFill row={44} />
              </TabsContent>
            ))}
          </Tabs>
        )}
      </div>
    </Card>
  )
}
