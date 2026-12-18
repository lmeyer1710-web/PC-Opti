import { useEffect, useState } from "react"
import { Button } from "@/components/ui/button"
import { Card } from "@/components/ui/card"
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from "@/components/ui/dialog"
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table"
import { Tabs, TabsContent, TabsList, TabsTrigger } from "@/components/ui/tabs"
import { ChangeDialog } from "@/components/ChangeDialog"
import { RuledFill } from "@/components/RuledFill"
import { api, type LogEntry, type RestorePoint } from "@/lib/api"

const areaLabel: Record<LogEntry["area"], string> = { registry: "Registry", service: "Service", powercfg: "Power plan", nvidia: "NVIDIA", setting: "Setting" }

export function RestoreLog() {
  const [points, setPoints] = useState<RestorePoint[]>([])
  const [log, setLog] = useState<LogEntry[]>([])
  const [tab, setTab] = useState("points")
  const [restoring, setRestoring] = useState<RestorePoint | null>(null)
  const [reverting, setReverting] = useState<LogEntry | null>(null)
  const [busy, setBusy] = useState(false)

  const load = async () => { setPoints(await api.getRestorePoints()); setLog(await api.getLog()) }
  useEffect(() => { load() }, [])

  const create = async () => { setBusy(true); await api.createRestorePoint(); await load(); setBusy(false) }

  return (
    <Tabs value={tab} onValueChange={setTab} asChild>
      <Card className="flex min-h-0 flex-col">
      <div className="flex h-12 shrink-0 items-stretch border-b border-seam">
        <TabsList className="h-auto border-b-0">
          <TabsTrigger value="points">
            Restore points <span className="text-fg-dim">{points.length}</span>
          </TabsTrigger>
          <TabsTrigger value="log">
            Change log <span className="text-fg-dim">{log.length}</span>
          </TabsTrigger>
        </TabsList>
        <div className="ml-auto flex items-stretch">
          {tab === "points" && <Button variant="primary" size="band" onClick={create} disabled={busy}>{busy ? "Creating…" : "Create restore point"}</Button>}
        </div>
      </div>

      <TabsContent value="points" className="flex min-h-0 flex-col overflow-auto">
          <Table>
            <colgroup><col className="w-[22%]" /><col className="w-[40%]" /><col className="w-[14%]" /><col className="w-[10%]" /><col className="w-[14%]" /></colgroup>
            <TableHeader>
              <TableRow className="hover:bg-transparent"><TableHead>Created</TableHead><TableHead>Description</TableHead><TableHead>Type</TableHead><TableHead className="text-right">Size</TableHead><TableHead /></TableRow>
            </TableHeader>
            <TableBody>
              {points.map((p) => (
                <TableRow key={p.id}>
                  <TableCell>{p.created}</TableCell>
                  <TableCell className="text-fg">{p.description}</TableCell>
                  <TableCell className="text-fg-muted">{p.type}</TableCell>
                  <TableCell className="text-right text-fg-muted">{p.sizeMb.toLocaleString()} MB</TableCell>
                  <TableCell className="text-right"><Button size="sm" variant="ghost" onClick={() => setRestoring(p)}>Restore</Button></TableCell>
                </TableRow>
              ))}
            </TableBody>
          </Table>
          <RuledFill row={45} />
      </TabsContent>

      <TabsContent value="log" className="flex min-h-0 flex-col overflow-auto">
          <Table>
            <colgroup><col className="w-[17%]" /><col className="w-[11%]" /><col className="w-[40%]" /><col className="w-[22%]" /><col className="w-[10%]" /></colgroup>
            <TableHeader>
              <TableRow className="hover:bg-transparent"><TableHead>Time</TableHead><TableHead>Area</TableHead><TableHead>Setting</TableHead><TableHead>Change</TableHead><TableHead /></TableRow>
            </TableHeader>
            <TableBody>
              {log.map((l) => (
                <TableRow key={l.id} className={l.reverted ? "text-fg-dim" : undefined}>
                  <TableCell>{l.time}</TableCell>
                  <TableCell className="text-fg-muted">{areaLabel[l.area]}</TableCell>
                  <TableCell className="truncate" title={l.target}>{l.target}</TableCell>
                  <TableCell className="text-fg-muted">{l.reverted ? "Reverted" : `${l.from} → ${l.to}`}</TableCell>
                  <TableCell className="text-right">
                    <Button size="sm" variant="ghost" disabled={l.reverted} onClick={() => setReverting(l)}>Revert</Button>
                  </TableCell>
                </TableRow>
              ))}
            </TableBody>
          </Table>
          <RuledFill row={45} />
      </TabsContent>

      <Dialog open={!!restoring} onOpenChange={(o) => !o && setRestoring(null)}>
        <DialogContent>
          <DialogHeader>
            <DialogTitle>Restore to {restoring?.created}?</DialogTitle>
            <span className="caption">{restoring?.type}</span>
          </DialogHeader>
          <DialogDescription>Windows restarts and rolls system settings back to this point. Your files aren't touched.</DialogDescription>
          <DialogFooter>
            <Button variant="ghost" size="band" className="ml-auto border-0 border-l border-l-seam" onClick={() => setRestoring(null)}>Cancel</Button>
            <Button variant="destructive" size="band" className="border-0 border-l border-l-seam" onClick={async () => { if (restoring) await api.restore(restoring.id); setRestoring(null) }}>Restore and restart</Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>

      <ChangeDialog
        open={!!reverting}
        onOpenChange={(o) => !o && setReverting(null)}
        title="Revert this change"
        description="PC-Opti will put back the original value."
        changes={reverting ? [{ kind: reverting.area, target: reverting.target, from: reverting.to, to: reverting.from }] : []}
        confirmLabel="Revert"
        onConfirm={async () => { if (reverting) await api.revert(reverting.id); await load() }}
      />
      </Card>
    </Tabs>
  )
}
