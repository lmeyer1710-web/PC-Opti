import { useEffect, useMemo, useState } from "react"
import { Badge, Button, Group, Progress, Select, Stack, Table, Text, TextInput } from "@mantine/core"
import { notifications } from "@mantine/notifications"
import { api, isTauri } from "@/lib/api"
import { judgeCapture } from "@/lib/benchVerdict"
import { SPEED_LABEL, stageText, type SavedSpeed, type SpeedProgress } from "@/lib/pcSpeed"
import { S } from "@/lib/strings"

const num = (v: number) => (v >= 100 ? Math.round(v).toLocaleString() : v.toFixed(1))

/** Real timings of the processor, memory and disk. Raw speed of this PC, never game fps. */
export function PcSpeed() {
  const [runs, setRuns] = useState<SavedSpeed[] | null>(null)
  const [label, setLabel] = useState("Baseline")
  const [progress, setProgress] = useState<SpeedProgress | null>(null)
  const [running, setRunning] = useState(false)
  const [stopping, setStopping] = useState(false)
  const [show, setShow] = useState<string | null>(null)
  const [against, setAgainst] = useState<string | null>(null)

  const load = () => api.getSpeedRuns().then((r) => { setRuns(r); setShow(r.length ? r[r.length - 1].id : null); setAgainst(r.length > 1 ? r[r.length - 2].id : null); setLabel(r.length ? "After changes" : "Baseline") }).catch((e) => notifications.show({ color: "red", title: "Couldn't read the saved tests", message: String(e) }))
  useEffect(() => { load() }, [])

  const start = async () => {
    setRunning(true)
    setProgress({ pass: 0, passes: 5, stage: "processor, one core" })
    try {
      const applied = (await api.getTweaks()).filter((t) => t.status === "applied").map((t) => t.id)
      await api.runSpeedTest(label.trim() || "Test", applied, setProgress)
      await load()
    } catch (e) {
      const msg = e instanceof Error ? e.message : String(e)
      // A stop the user asked for is not a failure.
      if (msg.startsWith("Stopped")) notifications.show({ title: "Test stopped", message: msg })
      else notifications.show({ color: "red", title: "The test did not finish", message: msg })
    } finally { setRunning(false); setStopping(false); setProgress(null) }
  }

  const current = runs?.find((r) => r.id === show)
  const before = runs?.find((r) => r.id === against)
  const judgement = useMemo(() => (current && before && current.id !== before.id ? judgeCapture(before.capture, current.capture) : null), [current, before])
  const options = (runs ?? []).map((r) => ({ value: r.id, label: `${r.label}, ${r.when}` }))
  const done = progress ? progress.pass * 4 : 0

  return (
    <Stack gap="lg">
      <Stack gap="xs">
        <Text size="sm">{SPEED_LABEL} It uses every processor core for about a minute and writes one 256 MB temporary file to your temp folder, which it deletes afterwards. Close other programs first for steadier numbers.</Text>
        {!isTauri() && <Badge color="orange" variant="light" w="fit-content">{S.pcSpeed.sampleDataNotFrom}</Badge>}
      </Stack>

      {running ? (
        <Stack gap="xs" maw={520}>
          <Group justify="space-between">
            <Text size="sm">{progress && progress.pass === 0 ? "Warming up (this pass is thrown away)" : stageText[progress?.stage ?? ""] ?? "Running"}{progress && progress.pass > 0 ? `, pass ${progress.pass} of ${progress.passes}` : ""}</Text>
            <Button variant="default" size="compact-sm" disabled={stopping} onClick={() => { setStopping(true); api.abortSpeedTest().catch((e) => { setStopping(false); notifications.show({ color: "red", title: "Could not stop the test", message: e instanceof Error ? e.message : String(e) }) }) }}>{stopping ? "Stopping..." : "Abort"}</Button>
          </Group>
          <Progress value={progress ? (done / ((progress.passes + 1) * 4)) * 100 : 0} size="sm" aria-label={S.pcSpeed.testProgress} />
        </Stack>
      ) : (
        <Group align="flex-end">
          <TextInput label={S.pcSpeed.nameThisTest} value={label} onChange={(e) => setLabel(e.currentTarget.value)} w={240} />
          <Button onClick={start} disabled={!runs}>{S.pcSpeed.runTest}</Button>
        </Group>
      )}

      {runs && runs.length === 0 && !running && <Text size="sm" c="dimmed">{S.pcSpeed.noTestsSavedYet}</Text>}

      {current && (
        <Stack gap="sm">
          <Group>
            <Select aria-label={S.pcSpeed.showTest} w={260} data={options} value={show} onChange={setShow} allowDeselect={false} />
            <Select aria-label={S.pcSpeed.compareWith} w={260} placeholder={S.pcSpeed.compareWith} data={options.filter((o) => o.value !== show)} value={against && against !== show ? against : null} onChange={setAgainst} clearable />
          </Group>
          <Table verticalSpacing="xs">
            <Table.Thead><Table.Tr><Table.Th>{S.pcSpeed.measured}</Table.Th><Table.Th>{S.pcSpeed.result}</Table.Th><Table.Th>{S.pcSpeed.variedBy}</Table.Th><Table.Th>{S.pcSpeed.eachPass}</Table.Th></Table.Tr></Table.Thead>
            <Table.Tbody>
              {current.capture.metrics.map((m) => (
                <Table.Tr key={m.id}>
                  <Table.Td>{m.label}</Table.Td>
                  <Table.Td>{num(m.mean)} {m.unit}</Table.Td>
                  <Table.Td>{m.spreadPct.toFixed(1)}%{m.noisy && <Badge ml="xs" color="yellow" variant="light">{S.pcSpeed.noisy}</Badge>}</Table.Td>
                  <Table.Td c="dimmed">{m.values.map(num).join(", ")}</Table.Td>
                </Table.Tr>
              ))}
            </Table.Tbody>
          </Table>
          {current.capture.notes.map((n) => <Text key={n} size="sm" c="yellow">{n}</Text>)}
          {judgement && <Text size="sm">{judgement.text}</Text>}
          <Text size="xs" c="dimmed">{current.capture.label} Saved {current.when}. "Varied by" is how much the passes differed; a change smaller than that is not a real change.</Text>
        </Stack>
      )}
    </Stack>
  )
}
