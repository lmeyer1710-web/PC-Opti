import { useCallback, useEffect, useRef, useState } from "react"
import { Alert, Button, DataList, Group, NumberInput, SegmentedControl, Stack, Table, Text, Title, Tooltip } from "@mantine/core"
import { notifications } from "@mantine/notifications"
import { ChangeDialog } from "@/components/ChangeDialog"
import { ConflictNotice } from "@/components/ConflictNotice"
import { Metric } from "@/components/Metric"
import { PageHeader } from "@/components/PageHeader"
import { SettingRow } from "@/components/SettingRow"
import { api, type Change, type FanStatus, type TestLoad } from "@/lib/api"
import { recommendedTargets } from "@/lib/fanTargets"
import { S } from "@/lib/strings"

const startChanges = (cpu: number, gpu: number): Change[] => [
  { kind: "setting", target: "Fan speeds", from: "Set by the BIOS", to: "Varies, ~15 min" },
  { kind: "setting", target: "CPU load", from: "Normal", to: "100% during test" },
  { kind: "setting", target: "CPU / GPU target", from: "None", to: `${cpu} / ${gpu} °C` },
  { kind: "setting", target: "Automatic fan control", from: "Off", to: "On at every boot" },
]

export function Fans() {
  const [st, setSt] = useState<FanStatus | null>(null)
  const [busy, setBusy] = useState<string | null>(null)
  const [load, setLoad] = useState<TestLoad>("cpu")
  const [cpu, setCpu] = useState(80)
  const [gpu, setGpu] = useState(75)
  const [why, setWhy] = useState<{ cpu: string; gpu: string } | null>(null)
  const editedTargets = useRef(false)
  const [confirm, setConfirm] = useState(false)

  const refresh = useCallback(async () => {
    try { setSt(await api.fanStatus()) } catch (e) { notifications.show({ color: "red", message: String(e) }) }
  }, [])
  useEffect(() => { refresh() }, [refresh])
  // Fill in targets that suit this PC. Anything the user already typed is left alone.
  useEffect(() => {
    api.getSystemInfo().then((si) => {
      const r = recommendedTargets(si.cpu, si.gpu)
      setWhy({ cpu: r.cpuWhy, gpu: r.gpuWhy })
      if (!editedTargets.current) { setCpu(r.cpu); setGpu(r.gpu) }
    }).catch(() => undefined)
  }, [])
  // The 3D window belongs to the test: close it when the test ends.
  const wasRunning = useRef(false)
  useEffect(() => {
    if (wasRunning.current && !st?.testRunning) api.closeStressWindow()
    wasRunning.current = !!st?.testRunning
  }, [st?.testRunning])
  useEffect(() => {
    if (!st?.testRunning) return
    const t = window.setInterval(refresh, 2000)
    return () => window.clearInterval(t)
  }, [st?.testRunning, refresh])

  const act = async (label: string, fn: () => Promise<unknown>, done?: string) => {
    setBusy(label)
    try { await fn(); if (done) notifications.show({ message: done }) } catch (e) { notifications.show({ color: "red", title: "That didn't work", message: String(e) }) }
    setBusy(null)
    refresh()
  }

  if (!st) return null
  const ready = st.library && st.pawnIO
  const plan = st.plan
  const svc = st.service

  return (
    <Stack gap="xl" maw={1100}>
      <PageHeader
        title="Fans"
        context={st.testRunning ? "Test running. Fans and CPU load change for a few minutes." : svc.running ? "Automatic control is on and following your plan." : plan ? "You have a plan, but automatic control is off." : "Measures what each fan does and sets the quietest speeds that stay cool."}
        actions={
          <>
            {!st.testRunning && (
              <Tooltip label={S.fans.playBlockCityExplanation}>
                <Button variant="default" loading={busy === "play"} onClick={() => act("play", api.openStressWindow, S.fans.blockCityOpenedWithoutFanTest)}>{S.fans.playBlockCity}</Button>
              </Tooltip>
            )}
            {st.testRunning ? <Button color="red" variant="light" loading={busy === "stop"} onClick={() => act("stop", api.fanStopTest)}>Stop test</Button>
              : ready ? <Button onClick={() => setConfirm(true)} disabled={!st.admin}>{plan ? "Run the test again" : "Start fan test"}</Button>
                : <Button loading={busy === "setup"} onClick={() => act("setup", api.fanSetup, "Fan control is ready.")}>Set up fan control</Button>}
          </>
        }
      />
      <ConflictNotice action="fans" />

      {!st.admin && <Alert color="orange" title="Administrator needed">Start Lathe as administrator. Windows only lets administrators control fans.</Alert>}
      {st.error && !st.testRunning && <Alert color="red" title="The last test didn't finish">{st.error}</Alert>}
      {!ready && !st.testRunning && (
        <Stack gap="sm" maw={620}>
          <Title order={2}>What setup installs</Title>
          <DataList withDivider labelWidth={160}>
            <DataList.Item>
              <DataList.ItemLabel>Sensor library</DataList.ItemLabel>
              <DataList.ItemValue>LibreHardwareMonitor, from NuGet. Reads temperatures and fan speeds. {st.library ? "Installed." : "Not installed yet."}</DataList.ItemValue>
            </DataList.Item>
            <DataList.Item>
              <DataList.ItemLabel>Driver</DataList.ItemLabel>
              <DataList.ItemValue>PawnIO, installed through winget or from its GitHub release, with its signature checked. Lets Lathe read and set motherboard fan speeds. {st.pawnIO ? "Installed." : "Not installed yet."}</DataList.ItemValue>
            </DataList.Item>
          </DataList>
          <Text size="sm" c="dimmed">Setup needs administrator rights. Nothing about your fans changes until you start a test and then choose to turn on automatic control, which you can remove here later to hand the fans back to the BIOS.</Text>
        </Stack>
      )}

      {st.testRunning && <Text size="sm" aria-live="polite">{st.progress || "Starting"}</Text>}

      {ready && !st.testRunning && (
        <Stack gap={0} maw={720}>
          <SettingRow label="Test with" hint={load === "game" ? "Start your game first and stay in one scene" : load === "gpu" ? "Opens a 3D window that loads the graphics card; keep it visible" : "Loads every CPU core"}>
            <SegmentedControl size="xs" aria-label="Test load" value={load} onChange={(v) => setLoad(v as TestLoad)} data={[{ value: "cpu", label: "CPU stress" }, { value: "gpu", label: "Block City (3D)" }, { value: "game", label: "My game" }]} />
          </SettingRow>
          <SettingRow label="CPU target" labelFor="cpu-t" hint={why?.cpu}>
            <NumberInput id="cpu-t" w={110} suffix=" °C" min={0} max={100} value={cpu} onChange={(v) => {
              editedTargets.current = true
              const target = typeof v === "number" ? v : Number(v)
              setCpu(Number.isFinite(target) ? target : 80)
            }} />
          </SettingRow>
          <SettingRow label="GPU target" labelFor="gpu-t" hint={why?.gpu}>
            <NumberInput id="gpu-t" w={110} suffix=" °C" min={0} max={100} value={gpu} onChange={(v) => {
              editedTargets.current = true
              const target = typeof v === "number" ? v : Number(v)
              setGpu(Number.isFinite(target) ? target : 75)
            }} />
          </SettingRow>
          <Text size="xs" c="dimmed">{S.fans.targetGuidance}</Text>
        </Stack>
      )}

      {plan && !st.testRunning && (
        <Stack gap="lg">
          <Group gap={48}>
            <Metric label="CPU under load" value={plan.predictedCpu} unit="°C" />
            {plan.predictedGpu != null && <Metric label="GPU under load" value={plan.predictedGpu} unit="°C" />}
            {svc.running && svc.cpu != null && <Metric label="CPU now" value={svc.cpu} unit="°C" />}
          </Group>
          <Table>
            <Table.Thead>
              <Table.Tr><Table.Th>Fan</Table.Th><Table.Th>What it does</Table.Th><Table.Th ta="right">Idle</Table.Th><Table.Th ta="right">Under load</Table.Th></Table.Tr>
            </Table.Thead>
            <Table.Tbody>
              {plan.fans.map((f) => (
                <Table.Tr key={f.fan}>
                  <Table.Td>{f.fan.replace(/^.* \/ /, "")}</Table.Td>
                  <Table.Td c="dimmed">
                    <Tooltip disabled={!f.curve.length} label={f.curve.map((p) => `${p.tempC} °C → ${p.duty}%`).join("   ")}><Text span inherit>{f.role}</Text></Tooltip>
                  </Table.Td>
                  <Table.Td ta="right">{f.floor == null ? "100%" : `${f.floor}%`}</Table.Td>
                  <Table.Td ta="right">{f.loadDuty}%</Table.Td>
                </Table.Tr>
              ))}
            </Table.Tbody>
          </Table>
          <Group gap="sm">
            {svc.running ? (
              <Button variant="default" loading={busy === "remove"} onClick={() => act("remove", api.fanRemove, "Fans are back on BIOS control.")}>Turn off automatic control</Button>
            ) : (
              <Button loading={busy === "apply"} disabled={!st.admin} onClick={() => act("apply", api.fanApply, "Automatic fan control is on.")}>Apply the plan</Button>
            )}
            <Text size="sm" c="dimmed">Fans return to BIOS control if the app stops, a sensor fails, or temperatures reach the limit.</Text>
          </Group>
        </Stack>
      )}

      <ChangeDialog
        opened={confirm}
        onClose={() => setConfirm(false)}
        title="Start the fan test"
        description="Keep the PC idle while it runs. If a temperature hits the safety limit, all fans go to 100% and the test stops."
        changes={startChanges(cpu, gpu)}
        confirmLabel="Start test"
        restorePointOption={false}
        onConfirm={async () => { await api.fanStartTest({ load, cpuTarget: cpu, gpuTarget: gpu }); await refresh() }}
      />
    </Stack>
  )
}
