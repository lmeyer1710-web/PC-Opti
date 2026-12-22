import { lazy, Suspense } from "react"
import { Box } from "@mantine/core"
import type { TrendChartProps } from "./TrendChartImpl"

// The chart library is the heaviest part of the app. Loading it on demand keeps it out of the
// first bundle; the placeholder holds the chart's height so nothing jumps when it arrives.
const Impl = lazy(() => import("./TrendChartImpl").then((m) => ({ default: m.TrendChartImpl })))

export function TrendChart(props: TrendChartProps) {
  return (
    <Suspense fallback={<Box role="img" aria-label={props.label} h={props.height ?? 220} />}>
      <Impl {...props} />
    </Suspense>
  )
}
