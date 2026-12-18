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
import { Input } from "@/components/ui/input"

const kindLabel = { registry: "Registry", service: "Service", powercfg: "Power plan", nvidia: "NVIDIA", setting: "Setting" } as const

const order: Category[] = ["Power", "GPU / NVIDIA", "CPU / AMD", "Network", "Windows services", "Visual effects"]

export function Optimizations() {
  const [tweaks, setTweaks] = useState<Tweak[]>([])
  const [selected, setSelected] = useState<Set<string>>(new Set(["power-throttling", "nv-latency", "mmcss"]))
  const [confirming, setConfirming] = useState(false)
  const [query, setQuery] = useState("")
  const [open, setOpen] = useState<string | null>(null)
  const [reverting, setReverting] = useState<Tweak | null>(null)

  const load = () => api.getTweaks().then(setTweaks)
  useEffect(() => { load() }, [])

  const chosen = useMemo(() => tweaks.filter((t) => selected.has(t.id) && t.status !== "unavailable"), [tweaks, selected])
  const confirmCount = chosen.filter(needsConfirmation).length
  const q = query.trim().toLowerCase()
  const visible = tweaks.filter((t) => !q || `${t.name} ${t.summary} ${t.category} ${t.changes.map((c) => c.target).join(" ")}`.toLowerCase().includes(q))
  const recommendedOpen = tweaks.filter((t) => t.recommended && t.status === "not-applied")
  const selectRecommended = () => setSelected(new Set(recommendedOpen.map((t) => t.id)))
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
            <label className="flex items-center border-l border-seam px-2">
              <span className="sr-only">Search optimizations</span>
              <Input type="search" placeholder="Search name or registry key" value={query} onChange={(e) => setQuery(e.target.value)} className="w-56" />
            </label>
            <Button variant="ghost" size="band" className="border-0 border-l border-l-seam" onClick={selectRecommended} disabled={recommendedOpen.length === 0}>Select recommended · {recommendedOpen.length}</Button>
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
              <TableHead className="text-right">Action</TableHead>
            </TableRow>
          </TableHeader>
          <TableBody>
            {visible.length === 0 && (
              <TableRow className="hover:bg-transparent"><TableCell colSpan={5} className="text-fg-muted">No optimization matches “{query}”.</TableCell></TableRow>
            )}
            {order.map((cat) => {
              const rows = visible.filter((t) => t.category === cat)
              if (!rows.length) return null
              return (
                <Fragment key={cat}>
                  <TableRow className="bg-panel-raised hover:bg-panel-raised">
                    <TableCell colSpan={5} className="caption">{cat} <span className="text-fg-dim">· {rows.length}</span></TableCell>
                  </TableRow>
                  {rows.map((t) => {
                    const off = t.status === "unavailable"
                    const expanded = open === t.id
                    return (
                      <Fragment key={t.id}>
                      <TableRow className={cn(off && "text-fg-dim hover:bg-transparent", expanded && "bg-panel-raised")}>
                        <TableCell className={cn(off ? "text-fg-dim" : "text-fg")}>
                          <button
                            className="flex w-full items-center gap-2 text-left disabled:cursor-default"
                            aria-expanded={expanded}
                            disabled={off}
                            onClick={() => setOpen(expanded ? null : t.id)}
                          >
                            <span aria-hidden className="w-3 text-fg-dim">{off ? "" : expanded ? "−" : "+"}</span>
                            <span className="truncate">{t.name}</span>
                            {t.recommended && !off && <span className="caption text-cyan">Rec</span>}
                          </button>
                        </TableCell>
                        <TableCell className="truncate text-fg-muted">{off ? "–" : t.summary}</TableCell>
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
                          {t.status === "applied" ? (
                            <Button size="sm" variant="ghost" onClick={() => setReverting(t)}>Revert</Button>
                          ) : (
                          <Switch
                            aria-label={`Select ${t.name}`}
                            checked={selected.has(t.id) && !off}
                            disabled={off}
                            onCheckedChange={(v) => toggle(t.id, v)}
                          />
                          )}
                        </TableCell>
                      </TableRow>
                      {expanded && (
                        <TableRow className="bg-panel-raised hover:bg-panel-raised">
                          <TableCell colSpan={5} className="p-0">
                            <div className="grid grid-cols-[120px_minmax(0,1.4fr)_minmax(0,1fr)_minmax(0,1fr)] border-t border-seam pl-9 text-body">
                              {t.changes.map((c, i) => (
                                <Fragment key={i}>
                                  <span className="py-1.5 text-fg-muted">{kindLabel[c.kind]}</span>
                                  <span className="truncate py-1.5 pr-4 text-fg" title={c.target}>{c.target}</span>
                                  <span className="truncate py-1.5 pr-4 text-fg-muted" title={c.from}>{c.from}</span>
                                  <span className="truncate py-1.5 pr-4 text-cyan" title={c.to}>{c.to}</span>
                                </Fragment>
                              ))}
                            </div>
                          </TableCell>
                        </TableRow>
                      )}
                      </Fragment>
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
      <ChangeDialog
        open={!!reverting}
        onOpenChange={(o) => !o && setReverting(null)}
        title={`Revert: ${reverting?.name ?? ""}`}
        description="These settings go back to the values they had before PC-Opti changed them."
        changes={(reverting?.changes ?? []).map((c) => ({ ...c, from: c.to, to: c.from }))}
        confirmLabel="Revert"
        onConfirm={async (opts) => {
          if (!reverting) return
          if (opts.createRestorePoint) { opts.onProgress(0, 2, "Creating restore point"); await api.createRestorePoint(`Before reverting ${reverting.name}`) }
          opts.onProgress(1, 2, "Reverting"); await api.revertTweak(reverting.id); await load()
        }}
      />
    </>
  )
}
