import { lazy, Suspense } from "react"
import type { TrendChartProps } from "./TrendChartImpl"

// The chart library is the heaviest part of the app. Loading it on demand keeps it out of the
// first bundle; the placeholder holds the chart's height so nothing jumps when it arrives.
const Impl = lazy(() => import("./TrendChartImpl").then((m) => ({ default: m.TrendChartImpl })))

export function TrendChart(props: TrendChartProps) {
  return (
    <Suspense fallback={<div role="img" aria-label={props.label} style={{ height: props.height ?? 220 }} />}>
      <Impl {...props} />
    </Suspense>
  )
}
