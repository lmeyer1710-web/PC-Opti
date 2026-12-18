import { Fragment, useEffect, useMemo, useState } from "react"
import { Button } from "@/components/ui/button"
import { Card } from "@/components/ui/card"
import { Switch } from "@/components/ui/switch"
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table"
import { Tooltip, TooltipContent, TooltipTrigger } from "@/components/ui/tooltip"
import { ChangeDialog } from "@/components/ChangeDialog"
import { Risk, Status } from "@/components/Risk"
import { api, needsConfirmation, type Category, type Tweak } from "@/lib/api"
import { cn } from "@/lib/utils"

const order: Category[] = ["Power", "GPU / NVIDIA", "CPU / AMD", "Network", "Windows services", "Visual effects"]

export function Optimizations() {
  const [tweaks, setTweaks] = useState<Tweak[]>([])
  const [selected, setSelected] = useState<Set<string>>(new Set(["power-throttling", "nv-latency", "mmcss"]))
  const [confirming, setConfirming] = useState(false)

  const load = () => api.getTweaks().then(setTweaks)
  useEffect(() => { load() }, [])

  const chosen = useMemo(() => tweaks.filter((t) => selected.has(t.id) && t.status !== "unavailable"), [tweaks, selected])
  const confirmCount = chosen.filter(needsConfirmation).length
  const toggle = (id: string, on: boolean) => setSelected((s) => { const n = new Set(s); if (on) n.add(id); else n.delete(id); return n })

  const apply = async (opts: { createRestorePoint: boolean; onProgress: (d: number, t: number, l: string) => void }) => {
    await api.applyTweaks(chosen.map((t) => t.id), opts)
    setSelected(new Set())
    await load()
  }

  const onApplyClick = () => {
    if (confirmCount > 0) setConfirming(true)
    else apply({ createRestorePoint: false, onProgress: () => {} })
  }

  return (
    <>
      <Card className="flex min-h-0 flex-col">
        <div className="flex h-12 shrink-0 items-stretch border-b border-seam">
          <div className="flex items-center gap-3 border-r border-seam px-4"><span className="caption">Selected</span><span className="text-title font-medium">{chosen.length}</span></div>
          <div className="flex items-center gap-3 border-r border-seam px-4"><span className="caption">Confirmed first</span><span className="text-title font-medium">{confirmCount}</span></div>
          <div className="flex items-center gap-3 border-r border-seam px-4"><span className="caption">Applied</span><span className="text-title font-medium text-cyan">{tweaks.filter((t) => t.status === "applied").length} / {tweaks.length}</span></div>
          <div className="ml-auto flex items-stretch">
            <Button variant="ghost" size="band" className="border-0 border-l border-l-seam" onClick={() => setSelected(new Set())} disabled={chosen.length === 0}>Clear selection</Button>
            <Button variant="primary" size="band" onClick={onApplyClick} disabled={chosen.length === 0}>Apply selected</Button>
          </div>
        </div>
        <div className="min-h-0 flex-1 overflow-auto">
        <Table>
          <colgroup>
            <col className="w-[26%]" /><col className="w-[38%]" /><col className="w-[12%]" /><col className="w-[14%]" /><col className="w-[10%]" />
          </colgroup>
          <TableHeader className="sticky top-0 z-10 bg-panel">
            <TableRow className="hover:bg-transparent">
              <TableHead>Name</TableHead>
              <TableHead>What it changes</TableHead>
              <TableHead>Risk</TableHead>
              <TableHead>Status</TableHead>
              <TableHead className="text-right">Apply</TableHead>
            </TableRow>
          </TableHeader>
          <TableBody>
            {order.map((cat) => {
              const rows = tweaks.filter((t) => t.category === cat)
              if (!rows.length) return null
              return (
                <Fragment key={cat}>
                  <TableRow className="bg-panel-raised hover:bg-panel-raised">
                    <TableCell colSpan={5} className="caption">{cat} <span className="text-fg-dim">· {rows.length}</span></TableCell>
                  </TableRow>
                  {rows.map((t) => {
                    const off = t.status === "unavailable"
                    return (
                      <TableRow key={t.id} className={cn(off && "text-fg-dim hover:bg-transparent")}>
                        <TableCell className={cn(off ? "text-fg-dim" : "text-fg")}>{t.name}</TableCell>
                        <TableCell className="truncate text-fg-muted" title={t.changes.map((c) => c.target).join("\n")}>{off ? "–" : t.summary}</TableCell>
                        <TableCell><Risk level={t.risk} /></TableCell>
                        <TableCell>
                          {off ? (
                            <Tooltip>
                              <TooltipTrigger asChild><button className="text-fg-dim underline decoration-dotted underline-offset-4">Not available</button></TooltipTrigger>
                              <TooltipContent>{t.unavailableReason}</TooltipContent>
                            </Tooltip>
                          ) : <Status status={t.status} />}
                        </TableCell>
                        <TableCell className="text-right">
                          <Switch
                            aria-label={`Select ${t.name}`}
                            checked={selected.has(t.id) && !off}
                            disabled={off || t.status === "applied"}
                            onCheckedChange={(v) => toggle(t.id, v)}
                          />
                        </TableCell>
                      </TableRow>
                    )
                  })}
                </Fragment>
              )
            })}
          </TableBody>
        </Table>
        </div>
      </Card>

      <ChangeDialog
        open={confirming}
        onOpenChange={setConfirming}
        title={`Apply ${chosen.length} optimizations`}
        description="These exact changes will be made. Each one is logged and can be reverted from Restore & log."
        changes={chosen.flatMap((t) => t.changes)}
        confirmLabel={`Apply ${chosen.length} changes`}
        onConfirm={apply}
      />
    </>
  )
}
