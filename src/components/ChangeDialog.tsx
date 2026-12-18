import { useState } from "react"
import { Button } from "@/components/ui/button"
import { Checkbox } from "@/components/ui/checkbox"
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from "@/components/ui/dialog"
import { Progress } from "@/components/ui/progress"
import { RegistrationMarks } from "@/components/ui/card"
import type { Change } from "@/lib/api"

interface Props {
  open: boolean
  onOpenChange: (open: boolean) => void
  title: string
  description: string
  changes: Change[]
  confirmLabel: string
  /** Hide the restore-point option for actions that change nothing on disk (e.g. a restart). */
  restorePointOption?: boolean
  onConfirm: (opts: { createRestorePoint: boolean; onProgress: (done: number, total: number, label: string) => void }) => Promise<void>
}

const kindLabel: Record<Change["kind"], string> = { registry: "Registry", service: "Service", powercfg: "Power plan", nvidia: "NVIDIA", setting: "Setting" }

/** Lists the exact changes before anything touches the registry or a service. */
export function ChangeDialog({ open, onOpenChange, title, description, changes, confirmLabel, onConfirm, restorePointOption = true }: Props) {
  const [restorePoint, setRestorePoint] = useState(true)
  const [progress, setProgress] = useState<{ done: number; total: number; label: string } | null>(null)

  const run = async () => {
    await onConfirm({ createRestorePoint: restorePointOption && restorePoint, onProgress: (done, total, label) => setProgress({ done, total, label }) })
    setProgress(null)
    onOpenChange(false)
  }

  return (
    <Dialog open={open} onOpenChange={(o) => { if (!progress) onOpenChange(o) }}>
      <DialogContent>
        <RegistrationMarks />
        <DialogHeader>
          <DialogTitle>{title}</DialogTitle>
          <span className="caption">{changes.length} {changes.length === 1 ? "setting" : "settings"}</span>
        </DialogHeader>
        <DialogDescription>{description}</DialogDescription>
        <div className="max-h-72 overflow-auto">
          <table className="w-full table-fixed border-collapse text-body">
            <colgroup><col className="w-[92px]" /><col /><col className="w-[96px]" /><col className="w-[96px]" /></colgroup>
            <thead className="sticky top-0 bg-panel">
              <tr className="border-b border-seam">
                <th className="caption h-8 pl-6 text-left">Area</th><th className="caption text-left">Setting</th><th className="caption text-left">Now</th><th className="caption pr-6 text-left">After</th>
              </tr>
            </thead>
            <tbody>
              {changes.map((c, i) => (
                <tr key={i} className="border-b border-seam last:border-0 align-top">
                  <td className="py-2 pl-6 text-fg-muted">{kindLabel[c.kind]}</td>
                  <td className="break-all py-2 pr-4 text-fg">{c.target}</td>
                  <td className="py-2 pr-2 text-fg-muted">{c.from}</td>
                  <td className="py-2 pr-6 text-cyan">{c.to}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
        {progress && (
          <div className="flex flex-col gap-2 border-t border-seam px-6 py-3">
            <div className="flex justify-between text-fg-muted"><span>{progress.label}</span><span>{progress.done} / {progress.total}</span></div>
            <Progress value={(progress.done / Math.max(1, progress.total)) * 100} />
          </div>
        )}
        <DialogFooter>
          {restorePointOption ? (
            <label htmlFor="rp-first" className="mr-auto flex items-center gap-3 px-6">
              <Checkbox id="rp-first" checked={restorePoint} onCheckedChange={(v) => setRestorePoint(v === true)} disabled={!!progress} />
              Create restore point first
            </label>
          ) : <span className="mr-auto" />}
          <Button variant="ghost" size="band" className="border-0 border-l border-l-seam" onClick={() => onOpenChange(false)} disabled={!!progress}>Cancel</Button>
          <Button variant="primary" size="band" onClick={run} disabled={!!progress}>{confirmLabel}</Button>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  )
}
