import { useEffect, useState } from "react"
import { Card } from "@/components/ui/card"
import { Progress } from "@/components/ui/progress"
import { LineGraph } from "@/components/LineGraph"
import { api, type SystemInfo, type SystemScore } from "@/lib/api"
import { useTelemetry } from "@/lib/useTelemetry"
import { cn } from "@/lib/utils"

function Readout({ label, value, unit, className }: { label: string; value: string; unit: string; className?: string }) {
  return (
    <div className={cn("flex flex-col gap-2 px-4 py-3", className)}>
      <span className="caption">{label}</span>
      <span className="flex items-baseline gap-1">
        <span className="text-metric font-medium">{value}</span>
        <span className="text-fg-muted">{unit}</span>
      </span>
    </div>
  )
}

export function Overview() {
  const history = useTelemetry()
  const [sys, setSys] = useState<SystemInfo | null>(null)
  const [score, setScore] = useState<SystemScore | null>(null)

  useEffect(() => {
    api.getSystemInfo().then(setSys)
    api.getScore().then(setScore)
  }, [])

  const now = history[history.length - 1]
  const ramPct = sys ? (now.ramUsedGb / sys.ramGb) * 100 : 0

  return (
    <Card className="flex h-full min-h-[560px] flex-col">
      <div className="grid grid-cols-6 divide-x divide-seam border-b border-seam">
        <Readout label="CPU temp" value={now.cpuTemp.toFixed(0)} unit="°C" />
        <Readout label="CPU load" value={now.cpuLoad.toFixed(0)} unit="%" />
        <Readout label="CPU clock" value={(now.cpuClock / 1000).toFixed(2)} unit="GHz" />
        <Readout label="GPU temp" value={now.gpuTemp.toFixed(0)} unit="°C" />
        <Readout label="GPU load" value={now.gpuLoad.toFixed(0)} unit="%" />
        <Readout label="GPU clock" value={now.gpuClock.toFixed(0)} unit="MHz" />
      </div>

      <div className="min-h-[180px] flex-1 border-b border-seam">
        <LineGraph
          min={30} max={90} step={10} unit="°"
          series={[
            { label: "CPU temp", values: history.map((h) => h.cpuTemp) },
            { label: "GPU temp", values: history.map((h) => h.gpuTemp), dashed: true },
          ]}
        />
      </div>

      <div className="grid grid-cols-4 divide-x divide-seam">
        <div className="flex flex-col gap-2 px-4 py-3">
          <span className="caption">Memory</span>
          <span className="flex items-baseline gap-1">
            <span className="text-metric font-medium">{now.ramUsedGb.toFixed(1)}</span>
            <span className="text-fg-muted">/ {sys?.ramGb ?? "–"} GB</span>
          </span>
          <Progress value={ramPct} />
          <span className="text-fg-muted">{sys ? `${sys.ramType}-${sys.ramSpeed} · EXPO on` : ""}</span>
        </div>
        <div className="flex flex-col gap-2 px-4 py-3">
          <span className="caption">Power plan</span>
          <span className="text-title font-semibold">{sys?.powerPlan ?? "–"}</span>
          <span className="flex items-center gap-2 text-fg-muted"><span aria-hidden className="size-1.5 circle bg-cyan" />Active</span>
        </div>
        <div className="flex flex-col gap-2 px-4 py-3">
          <span className="caption">Drivers</span>
          <span className="flex justify-between"><span className="text-fg-muted">GPU</span><span>{sys?.gpuDriver ?? "–"}</span></span>
          <span className="flex justify-between"><span className="text-fg-muted">Chipset</span><span>{sys?.chipsetDriver ?? "–"}</span></span>
        </div>
        <div className="flex flex-col gap-2 px-4 py-3">
          <span className="caption">System score</span>
          <span className="flex items-baseline gap-1">
            <span className="text-score font-medium text-cyan">{score?.score ?? "–"}</span>
            <span className="text-fg-muted">/ 100</span>
          </span>
          <span className="text-fg-muted">{score?.reason}</span>
        </div>
      </div>
    </Card>
  )
}
