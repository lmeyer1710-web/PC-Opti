import { Fragment, useEffect, useState } from "react"
import { Button } from "@/components/ui/button"
import { Card } from "@/components/ui/card"
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table"
import { ChangeDialog } from "@/components/ChangeDialog"
import { RuledFill } from "@/components/RuledFill"
import { api, type HealthFinding, type Severity } from "@/lib/api"
import { focusParam } from "@/lib/nav"
import { cn } from "@/lib/utils"

const sevOrder: Severity[] = ["problem", "warn", "info", "ok"]
const sevLabel: Record<Severity, string> = { problem: "Problem", warn: "Worth fixing", info: "Optional", ok: "OK" }
const sevDot: Record<Severity, string> = { problem: "bg-risk-high", warn: "bg-risk-medium", info: "bg-fg-muted", ok: "bg-risk-low" }

export function Health() {
  const [items, setItems] = useState<HealthFinding[]>([])
  const [checking, setChecking] = useState(false)
  const [checked, setChecked] = useState<string | null>(null)
  const [fixing, setFixing] = useState<HealthFinding | null>(null)
  const [biosNote, setBiosNote] = useState<HealthFinding | null>(null)
  const focus = focusParam()

  const run = async () => {
    setChecking(true)
    setItems(await api.getHealth())
    setChecked(new Date().toTimeString().slice(0, 8))
    setChecking(false)
  }
  useEffect(() => { run() }, [])

  const counts = sevOrder.map((s) => items.filter((i) => i.severity === s).length)

  return (
    <Card className="flex min-h-0 flex-col">
      <div className="flex h-12 shrink-0 items-stretch border-b border-seam">
        {sevOrder.map((s, i) => (
          <div key={s} className="flex items-center gap-3 border-r border-seam px-4">
            <span aria-hidden className={cn("size-1.5 circle", sevDot[s])} />
            <span className="caption">{sevLabel[s]}</span>
            <span className="text-title font-medium">{counts[i]}</span>
          </div>
        ))}
        <span className="flex items-center px-4 text-fg-muted">{checked ? `Checked ${checked}` : "Checking…"}</span>
        <div className="ml-auto flex items-stretch">
          <Button variant="primary" size="band" onClick={run} disabled={checking}>{checking ? "Checking…" : "Run health check"}</Button>
        </div>
      </div>
      <div className="flex min-h-0 flex-1 flex-col overflow-auto">
        <Table>
          <colgroup><col className="w-[16%]" /><col className="w-[13%]" /><col className="w-[34%]" /><col className="w-[25%]" /><col className="w-[12%]" /></colgroup>
          <TableHeader className="sticky top-0 z-10 bg-panel">
            <TableRow className="hover:bg-transparent">
              <TableHead>Check</TableHead><TableHead>Result</TableHead><TableHead>Details</TableHead><TableHead>How to fix</TableHead><TableHead className="text-right">Action</TableHead>
            </TableRow>
          </TableHeader>
          <TableBody>
            {(["Display", "GPU", "Memory", "CPU", "Storage", "Windows", "Network"] as const).map((area) => {
              const rows = items.filter((i) => i.area === area).sort((a, b) => sevOrder.indexOf(a.severity) - sevOrder.indexOf(b.severity))
              if (!rows.length) return null
              return (
                <Fragment key={area}>
                  <TableRow className="bg-panel-raised hover:bg-panel-raised"><TableCell colSpan={5} className="caption">{area}</TableCell></TableRow>
                  {rows.map((f) => (
                    <TableRow key={f.id} className={cn(focus === f.id && "bg-panel-raised outline-1 -outline-offset-1 outline-cyan")}>
                      <TableCell className="text-fg">{f.check}</TableCell>
                      <TableCell>
                        <span className="inline-flex items-center gap-2"><span aria-hidden className={cn("size-1.5 circle", sevDot[f.severity])} />{sevLabel[f.severity]}</span>
                      </TableCell>
                      <TableCell className="text-fg-muted">{f.detail}</TableCell>
                      <TableCell className="text-fg-muted">{f.fix || "–"}</TableCell>
                      <TableCell className="text-right">
                        {f.fixKind === "auto" && f.severity !== "ok" && <Button size="sm" onClick={() => setFixing(f)}>Fix</Button>}
                        {f.fixKind === "bios" && <Button size="sm" variant="ghost" onClick={() => setBiosNote(f)}>BIOS steps</Button>}
                        {f.fixKind === "manual" && <span className="text-fg-dim">By you</span>}
                      </TableCell>
                    </TableRow>
                  ))}
                </Fragment>
              )
            })}
          </TableBody>
        </Table>
        <RuledFill row={57} />
      </div>

      <ChangeDialog
        open={!!fixing}
        onOpenChange={(o) => !o && setFixing(null)}
        title={`Fix: ${fixing?.check ?? ""}`}
        description={fixing?.fix ?? ""}
        changes={fixing?.changes ?? []}
        confirmLabel="Apply fix"
        onConfirm={async (opts) => { if (fixing) await api.fixFinding(fixing.id, opts); setItems(await api.getHealth()) }}
      />
      <ChangeDialog
        open={!!biosNote}
        onOpenChange={(o) => !o && setBiosNote(null)}
        title={`In the BIOS: ${biosNote?.check ?? ""}`}
        description={`${biosNote?.fix ?? ""} PC-Opti can restart straight into the BIOS setup; save your work first.`}
        changes={biosNote ? [{ kind: "setting", target: "Restart into BIOS/UEFI setup (shutdown /r /fw)", from: "Running", to: "Restart in 10 s" }] : []}
        confirmLabel="Restart into BIOS"
        restorePointOption={false}
        onConfirm={async () => { await new Promise((r) => setTimeout(r, 400)) }}
      />
    </Card>
  )
}
