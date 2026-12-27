import { useState } from "react"
import { Alert, Badge, Button, Code, Group, List, Spoiler, Stack, Text } from "@mantine/core"
import { PageHeader } from "@/components/PageHeader"
import { getWakeReport, isTauri, type WakeReport as Report } from "@/lib/api"
import { S } from "@/lib/strings"

export function WakeReport() {
  const [report, setReport] = useState<Report | null>(null)
  const [busy, setBusy] = useState(false)
  const [problem, setProblem] = useState<"needs-admin" | "declined" | string | null>(null)

  const check = async (ask: boolean) => {
    setBusy(true); setProblem(null)
    try { setReport(await getWakeReport(ask)) } catch (e) { setProblem(String(e)) }
    setBusy(false)
  }

  return (
    <Stack gap="xl" maw={1100}>
      <PageHeader
        title={S.wakeReport.whoWokeMyPc}
        context="Reads what Windows recorded about the last wake, which devices and timers can wake it, and what is keeping it awake."
        actions={<Button loading={busy} onClick={() => check(true)}>{S.wakeReport.checkNow}</Button>}
      />
      {!isTauri() && <Group gap="sm"><Badge color="orange" variant="light">{S.wakeReport.sampleAnswerNotYour}</Badge><Text size="sm" c="dimmed">{S.wakeReport.shownBecauseTheApp}</Text></Group>}

      {problem === "declined" && <Alert color="gray" title={S.wakeReport.nothingWasRead}>{S.wakeReport.youChoseNotTo}</Alert>}
      {problem === "needs-admin" && <Alert color="orange" title={S.wakeReport.needsAdministratorRights}>{S.wakeReport.windowsOnlyLetsAdministrators}</Alert>}
      {problem && problem !== "declined" && problem !== "needs-admin" && <Alert color="orange" title={S.wakeReport.couldNotReadIt}>{problem}</Alert>}

      {!report && !problem && <Text c="dimmed">{S.wakeReport.pressCheckNowWindows}</Text>}

      {report && (
        <Stack gap="md">
          <Text fw={600}>{S.wakeReport.whatThisPointsAt}</Text>
          <List size="sm" spacing="xs">{report.guesses.map((g) => <List.Item key={g}>{g}</List.Item>)}</List>
          <Text fw={600} mt="md">{S.wakeReport.whatWindowsSaid}</Text>
          {report.raw.map((r) => (
            <Stack key={r.command} gap={4}>
              <Text size="sm" c="dimmed">{r.command}</Text>
              <Spoiler maxHeight={90} showLabel="Show all" hideLabel="Show less"><Code block>{r.text || "(nothing came back)"}</Code></Spoiler>
            </Stack>
          ))}
        </Stack>
      )}

      <Alert color="gray" variant="light" title={S.wakeReport.whatThisCanAnd}>
        {(report?.notes ?? ["Windows only keeps the most recent wake, and laptops using Modern Standby often can't name the source."]).map((n) => <Text size="sm" key={n} mb="xs">{n}</Text>)}
        <Text size="sm">{S.wakeReport.nothingIsChangedAnd}</Text>
      </Alert>
    </Stack>
  )
}
