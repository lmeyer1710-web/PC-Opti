import { useEffect, useMemo, useState } from "react"
import { Button } from "@/components/ui/button"
import { Card } from "@/components/ui/card"
import { Input } from "@/components/ui/input"
import { Progress } from "@/components/ui/progress"
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table"
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from "@/components/ui/dialog"
import { RegistrationMarks } from "@/components/ui/card"
import { LineGraph } from "@/components/LineGraph"
import { RuledFill } from "@/components/RuledFill"
import { api, type BenchmarkRun } from "@/lib/api"
import { cn } from "@/lib/utils"

const SECONDS = 60

/** Signed percentage change; for frame-time metrics lower is better, so the colour flips. */
function Delta({ now, base, lowerIsBetter = false, digits = 1 }: { now: number; base?: number; lowerIsBetter?: boolean; digits?: number }) {
  if (base === undefined || base === 0) return <span className="text-fg-dim">–</span>
  const pct = ((now - base) / base) * 100
  if (Math.abs(pct) < 0.5) return <span className="text-fg-muted">±0%</span>
  const good = lowerIsBetter ? pct < 0 : pct > 0
  return <span className={good ? "text-risk-low" : "text-risk-high"}>{pct > 0 ? "+" : "−"}{Math.abs(pct).toFixed(digits)}%</span>
}

export function Benchmarks() {
  const [runs, setRuns] = useState<BenchmarkRun[]>([])
  const [names, setNames] = useState<Record<string, string>>({})
  useEffect(() => { api.getTweaks().then((ts) => setNames(Object.fromEntries(ts.map((t) => [t.id, t.name])))) }, [])
  const [game, setGame] = useState<string>("Cyberpunk 2077")
  const [sel, setSel] = useState<string | null>(null)
  const [recording, setRecording] = useState(false)
  const [label, setLabel] = useState("after tweaks")
  const [elapsed, setElapsed] = useState<number | null>(null)

  const load = async () => setRuns(await api.getBenchmarks())
  useEffect(() => { load() }, [])

  const games = useMemo(() => [...new Set(runs.map((r) => r.game))], [runs])
  const list = runs.filter((r) => r.game === game)
  const baseline = list.find((r) => r.label === "baseline") ?? list[0]
  const current = list.find((r) => r.id === sel) ?? list[list.length - 1]

  const record = async () => {
    setElapsed(0)
    const run = await api.recordBenchmark(game, label.trim() || "run", SECONDS, setElapsed)
    await load()
    setSel(run.id)
    setElapsed(null)
    setRecording(false)
  }

  const ftMax = current ? Math.ceil(Math.max(...current.frameTimes, ...(baseline?.frameTimes ?? [])) / 5) * 5 : 40

  return (
    <Card className="flex min-h-0 flex-col">
      <div className="flex h-12 shrink-0 items-stretch border-b border-seam">
        <div role="tablist" aria-label="Game" className="flex items-stretch">
          {games.map((g) => (
            <button
              key={g} role="tab" aria-selected={g === game}
              onClick={() => { setGame(g); setSel(null) }}
              className={cn("relative border-r border-seam px-4 transition-colors hover:text-fg", g === game ? "text-fg after:absolute after:inset-x-0 after:bottom-0 after:h-0.5 after:bg-cyan" : "text-fg-muted")}
            >{g}</button>
          ))}
        </div>
        <span className="flex items-center px-4 text-fg-muted">{list.length} runs · baseline {baseline?.when.slice(5) ?? "–"}</span>
        <div className="ml-auto flex items-stretch">
          <Button variant="primary" size="band" onClick={() => setRecording(true)}>Record benchmark</Button>
        </div>
      </div>

      {current && (
        <div className="grid shrink-0 grid-cols-5 divide-x divide-seam border-b border-seam">
          {([
            ["Average", current.avgFps, baseline?.avgFps, "FPS", false],
            ["1% low", current.low1Fps, baseline?.low1Fps, "FPS", false],
            ["0.1% low", current.low01Fps, baseline?.low01Fps, "FPS", false],
            ["Stutters", current.stutters, baseline?.stutters, "", true],
            ["PC latency", current.latencyMs, baseline?.latencyMs, "ms", true],
          ] as const).map(([k, v, b, u, lower]) => (
            <div key={k} className="flex flex-col gap-2 px-4 py-3">
              <span className="caption">{k}</span>
              <span className="flex items-baseline gap-1">
                <span className="text-metric font-medium">{Number.isInteger(v) ? v : v.toFixed(1)}</span>
                <span className="text-fg-muted">{u}</span>
              </span>
              <span className="flex gap-2 text-fg-muted">{current.id === baseline?.id ? "Baseline" : <>vs baseline <Delta now={v} base={b} lowerIsBetter={lower} /></>}</span>
            </div>
          ))}
        </div>
      )}

      <div className="h-[200px] shrink-0 border-b border-seam">
        {current && (
          <LineGraph
            title={`Frame time · ${current.label}`}
            label="for the selected run and the baseline"
            min={0} max={ftMax} step={ftMax > 30 ? 10 : 5} unit=" ms"
            series={[
              { label: current.label, values: current.frameTimes },
              ...(baseline && baseline.id !== current.id ? [{ label: "baseline", values: baseline.frameTimes, dashed: true }] : []),
            ]}
          />
        )}
      </div>

      <div className="flex min-h-0 flex-1 flex-col overflow-auto">
        <Table>
          <colgroup><col className="w-[16%]" /><col className="w-[18%]" /><col className="w-[11%]" /><col className="w-[11%]" /><col className="w-[11%]" /><col className="w-[9%]" /><col className="w-[24%]" /></colgroup>
          <TableHeader className="sticky top-0 z-10 bg-panel">
            <TableRow className="hover:bg-transparent">
              <TableHead>When</TableHead><TableHead>Run</TableHead><TableHead className="text-right">Average</TableHead><TableHead className="text-right">1% low</TableHead><TableHead className="text-right">vs baseline</TableHead><TableHead className="text-right">Stutters</TableHead><TableHead className="pl-6">Tweaks active</TableHead>
            </TableRow>
          </TableHeader>
          <TableBody>
            {[...list].reverse().map((r) => (
              <TableRow
                key={r.id}
                aria-selected={r.id === current?.id}
                onClick={() => setSel(r.id)}
                className={cn("cursor-default", r.id === current?.id && "bg-panel-raised")}
              >
                <TableCell className="text-fg-muted">{r.when}</TableCell>
                <TableCell className="text-fg">
                  <button className="text-left" onClick={() => setSel(r.id)}>{r.label}</button>
                </TableCell>
                <TableCell className="text-right">{r.avgFps.toFixed(1)}</TableCell>
                <TableCell className="text-right">{r.low1Fps.toFixed(1)}</TableCell>
                <TableCell className="text-right">{r.id === baseline?.id ? <span className="text-fg-dim">Baseline</span> : <Delta now={r.low1Fps} base={baseline?.low1Fps} />}</TableCell>
                <TableCell className="text-right">{r.stutters}</TableCell>
                <TableCell className="truncate pl-6 text-fg-muted" title={r.tweaks.map((id) => names[id] ?? id).join("\n")}>{r.tweaks.length ? r.tweaks.map((id) => names[id] ?? id).join(", ") : "None"}</TableCell>
              </TableRow>
            ))}
          </TableBody>
        </Table>
        <RuledFill row={37} />
      </div>

      <Dialog open={recording} onOpenChange={(o) => { if (elapsed === null) setRecording(o) }}>
        <DialogContent>
          <RegistrationMarks />
          <DialogHeader>
            <DialogTitle>Record benchmark</DialogTitle>
            <span className="caption">{game}</span>
          </DialogHeader>
          <DialogDescription>
            Start {game}, get to a repeatable spot, then press Start. PresentMon captures {SECONDS} s of frame times. Use the same spot and settings for every run so the comparison is fair.
          </DialogDescription>
          <div className="flex flex-col gap-2 px-6 py-4">
            <label htmlFor="bench-label" className="caption">Run name</label>
            <Input id="bench-label" value={label} onChange={(e) => setLabel(e.target.value)} disabled={elapsed !== null} />
            {elapsed !== null && (
              <div className="flex flex-col gap-2 pt-2">
                <span className="flex justify-between text-fg-muted"><span>Capturing</span><span>{elapsed} / {SECONDS} s</span></span>
                <Progress value={(elapsed / SECONDS) * 100} />
              </div>
            )}
          </div>
          <DialogFooter>
            <span className="mr-auto" />
            <Button variant="ghost" size="band" className="border-0 border-l border-l-seam" onClick={() => setRecording(false)} disabled={elapsed !== null}>Cancel</Button>
            <Button variant="primary" size="band" onClick={record} disabled={elapsed !== null}>{elapsed !== null ? "Capturing…" : "Start capture"}</Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>
    </Card>
  )
}
