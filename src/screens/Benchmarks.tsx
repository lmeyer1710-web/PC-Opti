import { day, when } from "@/lib/format"
import { useEffect, useMemo, useState } from "react"
import { Button, Group, Modal, Progress, SegmentedControl, Select, Stack, Table, Text, TextInput, Tooltip } from "@mantine/core"
import { DriveLatency } from "@/components/DriveLatency"
import { Metric } from "@/components/Metric"
import { PcSpeed } from "@/components/PcSpeed"
import { PageHeader } from "@/components/PageHeader"
import { TrendChart } from "@/components/TrendChart"
import { TweakCheck } from "@/components/TweakCheck"
import { api, isTauri, type BenchmarkRun } from "@/lib/api"
import { go } from "@/lib/nav"
import { steps } from "@/lib/verdict"
import { S } from "@/lib/strings"

const SECONDS = 60
const pct = (now: number, base?: number) => (base ? ((now - base) / base) * 100 : undefined)

const named = (label: string) => label.charAt(0).toUpperCase() + label.slice(1)

export function Benchmarks() {
  const [runs, setRuns] = useState<BenchmarkRun[]>([])
  const [names, setNames] = useState<Record<string, string>>({})
  const [game, setGame] = useState("Cyberpunk 2077")
  const [sel, setSel] = useState<string | null>(null)
  const [recording, setRecording] = useState(false)
  const [label, setLabel] = useState("After tweaks")
  const [elapsed, setElapsed] = useState<number | null>(null)
  const [view, setView] = useState<"runs" | "speed" | "drives">("runs")

  const load = async () => setRuns(await api.getBenchmarks())
  useEffect(() => {
    load()
    api.getTweaks().then((ts) => setNames(Object.fromEntries(ts.map((t) => [t.id, t.name]))))
  }, [])

  const games = useMemo(() => [...new Set(runs.map((r) => r.game))], [runs])
  const list = runs.filter((r) => r.game === game)
  const baseline = list.find((r) => r.label === "baseline") ?? list[0]
  const current = list.find((r) => r.id === sel) ?? list[list.length - 1]
  const vsBase = current && baseline && current.id !== baseline.id
  const checked = useMemo(() => steps(runs, game), [runs, game])

  const record = async () => {
    setElapsed(0)
    const run = await api.recordBenchmark(game, label.trim() || "Run", SECONDS, setElapsed)
    await load()
    setSel(run.id)
    setElapsed(null)
    setRecording(false)
  }

  const views = <SegmentedControl size="xs" w="fit-content" aria-label={S.benchmarks.benchmarksView} value={view} onChange={(v) => setView(v as "runs" | "speed" | "drives")} data={[{ value: "runs", label: "Game runs" }, { value: "speed", label: "PC speed" }, { value: "drives", label: "Drive latency" }]} />
  if (view === "drives") {
    return (
      <Stack gap="lg" maw={1100}>
        <PageHeader title={S.benchmarks.benchmarks} context="How quickly your drives answer, over time" />
        {views}
        <DriveLatency />
      </Stack>
    )
  }
  if (view === "speed") {
    return (
      <Stack gap="lg" maw={1100}>
        <PageHeader title={S.benchmarks.benchmarks} context="Raw speed of the processor, memory and disk, measured on this PC" />
        {views}
        <PcSpeed />
      </Stack>
    )
  }

  return (
    <Stack gap="xl" maw={1100}>
      <PageHeader
        title={S.benchmarks.benchmarks}
        context={baseline && `${list.length} runs · compared with the baseline from ${day(baseline.when)}`}
        actions={<>
          {games.length > 0 && <Select aria-label={S.benchmarks.game} w={200} data={games} value={game} onChange={(g) => { if (g) { setGame(g); setSel(null) } }} allowDeselect={false} />}
          <Tooltip label={S.benchmarks.latheDoesNotCapture} disabled={api.canRecordBenchmark()}>
            <Button onClick={() => setRecording(true)} disabled={!api.canRecordBenchmark()}>{S.benchmarks.recordARun}</Button>
          </Tooltip>
        </>}
      />
      {views}

      {runs.length === 0 && (
        <Text c="dimmed" maw={560}>{S.benchmarks.noBenchmarkRunsYet}</Text>
      )}

      {current && (
        <Stack gap="md">
          <Group gap={56}>
            <Metric value={current.avgFps} decimals={1} countUp label={S.benchmarks.averageFps} diff={vsBase ? pct(current.avgFps, baseline.avgFps) : undefined} />
            <Metric value={current.low1Fps} decimals={1} countUp label={<Tooltip label={S.benchmarks.theFrameRateOf}><Text span>{S.benchmarks.n1LowFps}</Text></Tooltip>} diff={vsBase ? pct(current.low1Fps, baseline.low1Fps) : undefined} />
            <Metric value={current.stutters} countUp label={S.benchmarks.stutters} diff={vsBase ? pct(current.stutters, baseline.stutters) : undefined} lowerIsBetter />
          </Group>
          <TrendChart
            label={`Frame times for ${named(current.label)}${vsBase ? " and the baseline" : ""}`}
            height={200}
            unit=" ms"
            data={current.frameTimes.filter((_, i) => i % 2 === 0).map((v, i) => ({ i, [named(current.label)]: +v.toFixed(1), ...(vsBase ? { Baseline: +baseline.frameTimes[i * 2].toFixed(1) } : {}) }))}
            series={[{ name: named(current.label), color: "lathe.5" }, ...(vsBase ? [{ name: "Baseline", color: "dark.2", strokeDasharray: "4 4" }] : [])]}
          />
        </Stack>
      )}

      <TweakCheck
        steps={checked}
        names={names}
        sample={!isTauri()}
        onRepeat={() => { setLabel("Repeat run"); setRecording(true) }}
        onUndo={() => go("restore")}
      />

      <Table layout="fixed">
        <Table.Thead>
          <Table.Tr>
            <Table.Th w="22%">{S.benchmarks.when}</Table.Th>
            <Table.Th>{S.benchmarks.run}</Table.Th>
            <Table.Th w="14%" ta="right">{S.benchmarks.average}</Table.Th>
            <Table.Th w="14%" ta="right"><Tooltip label={S.benchmarks.theFrameRateOf2}><Text span fw="inherit">{S.benchmarks.n1Low}</Text></Tooltip></Table.Th>
            <Table.Th w="16%" ta="right">{S.benchmarks.n1LowVsBaseline}</Table.Th>
          </Table.Tr>
        </Table.Thead>
        <Table.Tbody>
          {[...list].reverse().map((r) => {
            const d = r.id === baseline?.id ? undefined : pct(r.low1Fps, baseline?.low1Fps)
            return (
              <Table.Tr key={r.id} onClick={() => setSel(r.id)} bg={r.id === current?.id ? "var(--mantine-color-dark-6)" : undefined} style={{ cursor: "pointer" }} aria-selected={r.id === current?.id}>
                <Table.Td c="dimmed">{when(r.when)}</Table.Td>
                <Table.Td>
                  <Tooltip label={r.tweaks.length ? r.tweaks.map((id) => names[id] ?? id).join(", ") : "No tweaks applied"}>
                    <Text size="sm" span>{named(r.label)}</Text>
                  </Tooltip>
                </Table.Td>
                <Table.Td ta="right">{r.avgFps.toFixed(1)}</Table.Td>
                <Table.Td ta="right">{r.low1Fps.toFixed(1)}</Table.Td>
                <Table.Td ta="right" c={d === undefined ? "dimmed" : d >= 0 ? "green" : "red"}>{d === undefined ? "–" : `${d >= 0 ? "+" : "−"}${Math.abs(d).toFixed(1)}%`}</Table.Td>
              </Table.Tr>
            )
          })}
        </Table.Tbody>
      </Table>

      <Modal opened={recording} onClose={() => elapsed === null && setRecording(false)} title={<Text fw={600}>Record a run in {game}</Text>} withCloseButton={elapsed === null}>
        <Stack gap="md">
          <Text size="sm" c="dimmed">Start the game and stand at a spot you can return to. PresentMon records {SECONDS} seconds of frames.</Text>
          <TextInput label={S.benchmarks.name} value={label} onChange={(e) => setLabel(e.currentTarget.value)} disabled={elapsed !== null} />
          {elapsed !== null && <Progress value={(elapsed / SECONDS) * 100} size="sm" aria-label={S.benchmarks.captureProgress} />}
          <Group justify="flex-end" gap="sm">
            <Button variant="default" onClick={() => setRecording(false)} disabled={elapsed !== null}>{S.benchmarks.cancel}</Button>
            <Button onClick={record} loading={elapsed !== null}>{S.benchmarks.startRecording}</Button>
          </Group>
        </Stack>
      </Modal>
    </Stack>
  )
}
