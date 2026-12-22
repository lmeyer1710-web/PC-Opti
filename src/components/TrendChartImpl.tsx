import { LineChart, type LineChartSeries } from "@mantine/charts"

export interface TrendChartProps {
  data: Record<string, number | null>[]
  series: LineChartSeries[]
  unit: string
  height?: number
  yDomain?: [number, number]
  label: string
}

/** A quiet line chart: thin lines, horizontal grid only, no dots, no animation. */
export function TrendChartImpl({ data, series, unit, height = 220, yDomain, label }: TrendChartProps) {
  // A screen reader cannot see the lines, so the label also says where each one ends and how far it ranged.
  const summary = series.map(({ name }) => {
    const v = data.map((d) => d[name]).filter((x): x is number => typeof x === "number")
    return v.length ? `${name} now ${v[v.length - 1]}${unit ?? ""}, from ${Math.min(...v)} to ${Math.max(...v)}${unit ?? ""}` : ""
  }).filter(Boolean).join("; ")
  return (
    <LineChart
      role="img"
      aria-label={summary ? `${label}. ${summary}.` : label}
      lineChartProps={{ accessibilityLayer: false }}
      h={height}
      data={data}
      dataKey="i"
      series={series}
      unit={unit}
      withDots={false}
      withXAxis={false}
      withLegend
      legendProps={{ verticalAlign: "top", height: 32 }}
      gridAxis="x"
      strokeDasharray="0"
      curveType="linear"
      strokeWidth={1.5}
      yAxisProps={yDomain ? { domain: yDomain } : undefined}
      lineProps={{ isAnimationActive: false }}
      tooltipAnimationDuration={0}
    />
  )
}
