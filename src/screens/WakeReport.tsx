import { useState } from "react"
import { Alert, Badge, Button, Code, Group, List, Spoiler, Stack, Text } from "@mantine/core"
import { PageHeader } from "@/components/PageHeader"
import { getWakeReport, isTauri, type WakeReport as Report } from "@/lib/api"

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
        title="Who woke my PC"
        context="Reads what Windows recorded about the last wake, which devices and timers can wake it, and what is keeping it awake."
        actions={<Button loading={busy} onClick={() => check(true)}>Check now</Button>}
      />
      {!isTauri() && <Group gap="sm"><Badge color="orange" variant="light">Sample answer, not your PC</Badge><Text size="sm" c="dimmed">Shown because the app is running in a browser. The desktop app asks Windows.</Text></Group>}

      {problem === "declined" && <Alert color="gray" title="Nothing was read">You chose not to allow it, so nothing was read and nothing was changed. Press Check now to try again.</Alert>}
      {problem === "needs-admin" && <Alert color="orange" title="Needs administrator rights">Windows only lets administrators read this. Press Check now and Windows will ask you first.</Alert>}
      {problem && problem !== "declined" && problem !== "needs-admin" && <Alert color="orange" title="Could not read it">{problem}</Alert>}

      {!report && !problem && <Text c="dimmed">Press Check now. Windows will ask before Lathe reads anything, and Lathe changes nothing.</Text>}

      {report && (
        <Stack gap="md">
          <Text fw={600}>What this points at (a guess from the answers below)</Text>
          <List size="sm" spacing="xs">{report.guesses.map((g) => <List.Item key={g}>{g}</List.Item>)}</List>
          <Text fw={600} mt="md">What Windows said</Text>
          {report.raw.map((r) => (
            <Stack key={r.command} gap={4}>
              <Text size="sm" c="dimmed">{r.command}</Text>
              <Spoiler maxHeight={90} showLabel="Show all" hideLabel="Show less"><Code block>{r.text || "(nothing came back)"}</Code></Spoiler>
            </Stack>
          ))}
        </Stack>
      )}

      <Alert color="gray" variant="light" title="What this can and can't tell you">
        {(report?.notes ?? ["Windows only keeps the most recent wake, and laptops using Modern Standby often can't name the source."]).map((n) => <Text size="sm" key={n} mb="xs">{n}</Text>)}
        <Text size="sm">Nothing is changed and nothing is sent anywhere. If you want a device to stop waking the PC, that is a separate step you choose yourself.</Text>
      </Alert>
    </Stack>
  )
}
