import { useEffect, useRef, useState } from "react"

interface Series { values: number[]; dashed?: boolean; label: string }

/** 1px line graph (style.md): cyan primary series, dashed muted secondary, seam gridlines. */
export function LineGraph({ series, min, max, step, unit, title = "Temperature · last 60 s", label = "over the last minute" }: { series: Series[]; min: number; max: number; step: number; unit: string; title?: string; label?: string }) {
  const ref = useRef<HTMLDivElement>(null)
  const [size, setSize] = useState({ w: 0, h: 0 })

  useEffect(() => {
    if (!ref.current) return
    const ro = new ResizeObserver(([e]) => setSize({ w: Math.floor(e.contentRect.width), h: Math.floor(e.contentRect.height) }))
    ro.observe(ref.current)
    return () => ro.disconnect()
  }, [])

  const left = 48, right = 12, top = 40, bottom = 12
  const plotW = Math.max(0, size.w - left - right)
  const plotH = Math.max(0, size.h - top - bottom)
  const y = (v: number) => top + plotH - ((v - min) / (max - min)) * plotH
  const ticks: number[] = []
  for (let v = min; v <= max; v += step) ticks.push(v)

  return (
    <div ref={ref} className="relative h-full w-full">
      <div className="absolute left-4 top-2 flex gap-6">
        <span className="caption text-fg">{title}</span>
        {series.map((s) => (
          <span key={s.label} className="caption flex items-center gap-2">
            <svg width="16" height="2" aria-hidden><line x1="0" y1="1" x2="16" y2="1" stroke={s.dashed ? "var(--color-fg-muted)" : "var(--color-cyan)"} strokeWidth="1" strokeDasharray={s.dashed ? "3 3" : undefined} /></svg>
            {s.label}
          </span>
        ))}
      </div>
      {size.w > 0 && (
        <svg width={size.w} height={size.h} className="block" role="img" aria-label={series.map((s) => s.label).join(" and ") + " " + label}>
          {ticks.map((v) => (
            <g key={v}>
              <line x1={left} x2={size.w - right} y1={Math.round(y(v)) + 0.5} y2={Math.round(y(v)) + 0.5} stroke="var(--color-seam)" strokeWidth="1" shapeRendering="crispEdges" />
              <text x={left - 8} y={y(v) + 4} textAnchor="end" fontSize="11" fill="var(--color-fg-dim)">{v}{unit}</text>
            </g>
          ))}
          {series.map((s) => {
            const n = s.values.length
            const pts = s.values.map((v, i) => `${(left + (i / Math.max(1, n - 1)) * plotW).toFixed(1)},${y(v).toFixed(1)}`).join(" ")
            return <polyline key={s.label} points={pts} fill="none" stroke={s.dashed ? "var(--color-fg-muted)" : "var(--color-cyan)"} strokeWidth="1" strokeDasharray={s.dashed ? "3 3" : undefined} strokeLinejoin="round" />
          })}
        </svg>
      )}
    </div>
  )
}
