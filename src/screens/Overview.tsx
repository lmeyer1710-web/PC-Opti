import { toUnit, unitLabel, useTempUnit } from "@/lib/units"
import { notifications } from "@mantine/notifications"
import { useEffect, useState } from "react"
import { Anchor, Button, Collapse, DataList, Group, Stack, Text, Title } from "@mantine/core"
import { useDisclosure } from "@mantine/hooks"
import { AlertsList } from "@/components/AlertsList"
import { GamesStrip } from "@/components/GamesStrip"
import { Metric } from "@/components/Metric"
import { PowerDraw } from "@/components/PowerDraw"
import { ReapplyBanner } from "@/components/ReapplyBanner"
import { NeedsLook } from "@/components/NeedsLook"
import { Reveal } from "@/components/Reveal"
import { PageHeader } from "@/components/PageHeader"
import { TrendChart } from "@/components/TrendChart"
import { api, isTauri, type Game, type HealthFinding, type LogEntry, type SystemInfo, type SystemScore, type UpdateStatus } from "@/lib/api"
import type { AlertsView } from "@/lib/alerts"
import type { ResetTweak } from "@/lib/history"
import { homeStatus, needsLook, recentGames } from "@/lib/home"
import { kindLabel, shortTarget } from "@/components/ChangeList"
import { when } from "@/lib/format"
import { go } from "@/lib/nav"
import { useTelemetry } from "@/lib/useTelemetry"

export function Overview() {
  const history = useTelemetry()
  const unit = useTempUnit()
  const [sys, setSys] = useState<SystemInfo | null>(null)
  const [score, setScore] = useState<SystemScore | null>(null)
  const [recent, setRecent] = useState<LogEntry[]>([])
  const [findings, setFindings] = useState<HealthFinding[] | null>(null)
  const [healthFailed, setHealthFailed] = useState(false)
  const [update, setUpdate] = useState<UpdateStatus | null>(null)
  const [games, setGames] = useState<Game[]>([])
  const [alerts, setAlerts] = useState<AlertsView | null>(null)
  const [reset, setReset] = useState<ResetTweak[]>([])
  const [tweakNames, setTweakNames] = useState<Record<string, string>>({})
  const [busy, setBusy] = useState(false)
  const [breakdown, { toggle: toggleBreakdown }] = useDisclosure(false)
  const [sensors, { toggle: toggleSensors }] = useDisclosure(false)
  const [graph, { toggle: toggleGraph }] = useDisclosure(false)
  const [power, { toggle: togglePower }] = useDisclosure(false)

  useEffect(() => {
    const fail = (e: unknown) => notifications.show({ color: "red", title: "Couldn't read your system", message: String(e) })
    api.getSystemInfo().then(setSys).catch(fail)
    api.getScore().then(setScore).catch(() => undefined)
    api.getHealth().then(setFindings).catch(() => setHealthFailed(true))
    api.getAlerts().then((v) => setAlerts(v && Array.isArray(v.alerts) && Array.isArray(v.history) ? v : null)).catch(() => undefined)
    api.getUpdateStatus().then(setUpdate).catch(() => undefined)
    api.getGames().then((g) => setGames(recentGames(g))).catch(() => undefined)
    api.getResetTweaks().then(setReset).catch(() => undefined)
    api.getTweaks().then((t) => setTweakNames(Object.fromEntries(t.map((x) => [x.id, x.name])))).catch(() => undefined)
    api.getLog().then((l) => setRecent(l.filter((e) => !e.reverted).slice(0, 3))).catch(() => undefined)
  }, [])

  const blank = { t: 0, cpuTemp: null, cpuLoad: null, cpuClock: null, gpuTemp: null, gpuLoad: null, gpuClock: null, ramUsedGb: null }
  const now = history[history.length - 1] ?? blank
  const r1 = (v: number | null) => (v == null ? null : +v.toFixed(1))
  const items = needsLook(findings ?? [], update)
  const status = homeStatus(items, score, findings !== null)
  const restorePoint = async () => {
    setBusy(true)
    try { await api.createRestorePoint(); notifications.show({ message: "Restore point created." }) }
    catch (e) { notifications.show({ color: "red", title: "That didn't work", message: String(e) }) }
    setBusy(false)
  }

  return (
    <Stack gap="xl" maw={1100}>
      <PageHeader
        title="Home"
        context={sys && `${sys.cpu} · ${sys.gpu} · ${sys.windows}`}
        actions={<>
          <Button variant="default" onClick={() => go("health")}>Run health check</Button>
          <Button variant="default" onClick={restorePoint} loading={busy}>Create restore point</Button>
        </>}
      />

      <Reveal><Stack gap="sm">
        <Group gap="xl" align="flex-end">
          <Metric value={score?.score ?? "–"} label="System score out of 100" size="xl" color="lathe" countUp />
          <Stack gap={6} pb={4}>
            <Text size="lg" fw={500}>{findings ? status.sentence : healthFailed ? "The health check couldn't be read." : "Checking your PC."}</Text>
            {status.detail && <Text size="sm" c="dimmed">{status.detail}</Text>}
            <Group gap="md">
              {(findings || healthFailed) && <Button onClick={() => go(status.primary.screen, status.primary.focus)}>{status.primary.label}</Button>}
              {score && <Anchor size="sm" component="button" onClick={toggleBreakdown}>{breakdown ? "Hide" : "Where points are lost"}</Anchor>}
            </Group>
          </Stack>
        </Group>
        <Collapse expanded={breakdown}>
          <DataList withDivider labelWidth={220} maw={420} mt="sm">
            {score?.factors.filter((f) => f.points < f.max).map((f) => (
              <DataList.Item key={f.label}>
                <DataList.ItemLabel>{f.label}</DataList.ItemLabel>
                <DataList.ItemValue>
                  <Text size="sm" span c="orange">{f.points}</Text>
                  <Text size="sm" span c="dimmed"> / {f.max}</Text>
                </DataList.ItemValue>
              </DataList.Item>
            ))}
          </DataList>
        </Collapse>
      </Stack></Reveal>

      <ReapplyBanner items={reset} names={tweakNames} onReview={() => go("restore")} />

      {alerts && (
        <Reveal index={2}>
          <AlertsList
            view={alerts}
            sample={!isTauri()}
            onDismiss={(key) => api.dismissAlert(key).then(setAlerts).catch((e) => notifications.show({ color: "red", title: "Could not dismiss that alert", message: String(e) }))}
            onSnooze={(key, hours) => api.snoozeAlert(key, hours).then(setAlerts).catch((e) => notifications.show({ color: "red", title: "Could not snooze that alert", message: String(e) }))}
          />
        </Reveal>
      )}

      {(findings || healthFailed) && (
        <Reveal index={4}><Stack gap="sm">
          <Title order={2}>Needs a look</Title>
          <NeedsLook items={items} unchecked={findings === null} onOpen={(i) => go(i.screen, i.focus)} onAll={() => go("health")} />
        </Stack></Reveal>
      )}

      {games.length > 0 && (
        <Reveal index={6}><Stack gap="sm">
          <Title order={2}>Your games</Title>
          <GamesStrip games={games} onOpen={() => go("profiles")} />
        </Stack></Reveal>
      )}
      <Reveal index={8}><Stack gap="md">
        <Title order={2}>Right now</Title>
        <Group gap={56}>
          <Metric value={now.cpuTemp == null ? null : toUnit(now.cpuTemp, unit)} decimals={0} unit={unitLabel(unit)} label="CPU temperature" />
          <Metric value={now.gpuTemp == null ? null : toUnit(now.gpuTemp, unit)} decimals={0} unit={unitLabel(unit)} label="GPU temperature" />
          <Metric value={now.cpuLoad} decimals={0} unit="%" label="CPU load" />
          <Metric value={now.gpuLoad} decimals={0} unit="%" label="GPU load" />
        </Group>
        <Anchor size="sm" component="button" onClick={toggleGraph} w="fit-content">{graph ? "Hide graph" : "Show graph"}</Anchor>
        {graph && (
          <TrendChart
            label="CPU and GPU temperature over the last minute"
            data={history.map((h, i) => ({ i, CPU: r1(h.cpuTemp == null ? null : toUnit(h.cpuTemp, unit)), GPU: r1(h.gpuTemp == null ? null : toUnit(h.gpuTemp, unit)) }))}
            series={[{ name: "CPU", color: "lathe.5" }, { name: "GPU", color: "dark.2", strokeDasharray: "4 4" }]}
            unit="°"
            yDomain={[toUnit(30, unit), toUnit(90, unit)]}
          />
        )}
        <Anchor size="sm" component="button" onClick={togglePower} w="fit-content">{power ? "Hide power draw" : "Power draw (parts only)"}</Anchor>
        {power && <PowerDraw samples={history} />}
        <Anchor size="sm" component="button" onClick={toggleSensors} w="fit-content">{sensors ? "Hide sensors" : "Clocks, memory and driver versions"}</Anchor>
        <Collapse expanded={sensors}>
          <DataList withDivider labelWidth={160} maw={420}>
            <DataList.Item><DataList.ItemLabel>CPU clock</DataList.ItemLabel><DataList.ItemValue>{now.cpuClock == null ? "–" : `${(now.cpuClock / 1000).toFixed(2)} GHz`}</DataList.ItemValue></DataList.Item>
            <DataList.Item><DataList.ItemLabel>GPU clock</DataList.ItemLabel><DataList.ItemValue>{now.gpuClock == null ? "–" : `${now.gpuClock.toFixed(0)} MHz`}</DataList.ItemValue></DataList.Item>
            <DataList.Item><DataList.ItemLabel>Memory in use</DataList.ItemLabel><DataList.ItemValue>{now.ramUsedGb == null ? "–" : now.ramUsedGb.toFixed(1)} of {sys?.ramGb} GB · {sys?.ramType}-{sys?.ramSpeed}</DataList.ItemValue></DataList.Item>
            <DataList.Item><DataList.ItemLabel>Power plan</DataList.ItemLabel><DataList.ItemValue>{sys?.powerPlan}</DataList.ItemValue></DataList.Item>
            <DataList.Item><DataList.ItemLabel>GPU driver</DataList.ItemLabel><DataList.ItemValue>{sys?.gpuDriver}</DataList.ItemValue></DataList.Item>
            <DataList.Item><DataList.ItemLabel>Chipset driver</DataList.ItemLabel><DataList.ItemValue>{sys?.chipsetDriver}</DataList.ItemValue></DataList.Item>
          </DataList>
        </Collapse>
      </Stack></Reveal>

      {recent.length > 0 && (
        <Reveal index={10}><Stack gap="md">
          <Group justify="space-between">
            <Title order={2}>Recent changes</Title>
            <Anchor size="sm" component="button" onClick={() => go("restore")}>All changes and restore points</Anchor>
          </Group>
          <DataList withDivider labelWidth={160} maw={620}>
            {recent.map((e) => (
              <DataList.Item key={e.id}>
                <DataList.ItemLabel>{when(e.time)}</DataList.ItemLabel>
                <DataList.ItemValue>
                  <Text size="sm" span title={`${kindLabel[e.area]}: ${e.target}`}>{shortTarget(e.target)}</Text>
                  <Text size="sm" span c="dimmed"> {e.from} → {e.to}</Text>
                </DataList.ItemValue>
              </DataList.Item>
            ))}
          </DataList>
        </Stack></Reveal>
      )}

    </Stack>
  )
}
