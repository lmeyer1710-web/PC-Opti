import { LineChart, type LineChartSeries } from "@mantine/charts"

interface Props {
  data: Record<string, number | null>[]
  series: LineChartSeries[]
  unit: string
  height?: number
  yDomain?: [number, number]
  label: string
}

/** A quiet line chart: thin lines, horizontal grid only, no dots, no animation. */
export function TrendChart({ data, series, unit, height = 220, yDomain, label }: Props) {
  return (
    <LineChart
      role="img"
      aria-label={label}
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
