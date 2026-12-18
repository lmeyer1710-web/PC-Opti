import { useEffect, useState, type ReactNode } from "react"
import { Button } from "@/components/ui/button"
import { Card } from "@/components/ui/card"
import { Input } from "@/components/ui/input"
import { Switch } from "@/components/ui/switch"
import { Tabs, TabsList, TabsTrigger } from "@/components/ui/tabs"
import { api, type Settings } from "@/lib/api"
import { RuledFill } from "@/components/RuledFill"

function Row({ id, label, help, children }: { id: string; label: string; help: string; children: ReactNode }) {
  return (
    <div className="grid min-h-[52px] grid-cols-[260px_1fr_280px] items-stretch border-b border-seam">
      <label htmlFor={id} className="flex items-center border-r border-seam px-4 text-fg">{label}</label>
      <span className="flex items-center border-r border-seam px-4 text-fg-muted">{help}</span>
      <div className="flex items-center justify-end px-4">{children}</div>
    </div>
  )
}

export function SettingsScreen() {
  const [s, setS] = useState<Settings | null>(null)
  const [saved, setSaved] = useState(false)
  useEffect(() => { api.getSettings().then(setS) }, [])
  if (!s) return null
  const up = (patch: Partial<Settings>) => { setS({ ...s, ...patch }); setSaved(false) }

  return (
    <Card className="flex flex-col">
      <div className="grid h-9 grid-cols-[260px_1fr_280px] border-b border-seam">
        <span className="caption flex items-center border-r border-seam px-4">Setting</span>
        <span className="caption flex items-center border-r border-seam px-4">What it does</span>
        <span className="caption flex items-center justify-end px-4">Value</span>
      </div>
      <Row id="startup" label="Start with Windows" help="Runs the game watcher and fan control at sign-in">
        <Switch id="startup" checked={s.startWithWindows} onCheckedChange={(v) => up({ startWithWindows: v })} />
      </Row>
      <Row id="rp" label="Restore point before every change" help="Default for the confirmation dialog">
        <Switch id="rp" checked={s.restorePointFirst} onCheckedChange={(v) => up({ restorePointFirst: v })} />
      </Row>
      <Row id="refresh" label="Telemetry refresh" help="How often Overview reads sensors, in milliseconds">
        <Input id="refresh" type="number" min={250} step={250} className="w-28 text-right" value={s.refreshMs} onChange={(e) => up({ refreshMs: Number(e.target.value) })} />
      </Row>
      <Row id="unit" label="Temperature unit" help="Applies to Overview and the fan curves">
        <Tabs value={s.tempUnit} onValueChange={(v) => up({ tempUnit: v as Settings["tempUnit"] })}>
          <TabsList id="unit" className="h-8 border border-seam-strong">
            <TabsTrigger value="C" className="w-12 justify-center border-seam-strong px-0 data-[state=active]:text-cyan data-[state=active]:after:hidden">°C</TabsTrigger>
            <TabsTrigger value="F" className="w-12 justify-center border-r-0 px-0 data-[state=active]:text-cyan data-[state=active]:after:hidden">°F</TabsTrigger>
          </TabsList>
        </Tabs>
      </Row>
      <Row id="watcher" label="Game watcher" help="Applies game profiles when a detected game starts">
        <Switch id="watcher" checked={s.gameWatcher} onCheckedChange={(v) => up({ gameWatcher: v })} />
      </Row>
      <Row id="key" label="Claude API key" help="Stored encrypted for your Windows account">
        <Input id="key" type="password" placeholder="sk-ant-…" className="w-full" value={s.claudeKey} onChange={(e) => up({ claudeKey: e.target.value })} />
      </Row>
      <RuledFill row={52} />
      <div className="flex h-12 items-stretch justify-end border-t border-seam">
        {saved && <span className="flex items-center px-4 text-fg-muted">Saved</span>}
        <Button variant="primary" size="band" onClick={async () => { await api.saveSettings(s); setSaved(true) }}>Save settings</Button>
      </div>
    </Card>
  )
}
