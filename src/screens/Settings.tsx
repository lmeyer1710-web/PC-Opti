import { SelfCheck } from "@/components/SelfCheck"
import { setTempUnit, type TempUnit } from "@/lib/units"
import { useEffect, useRef, useState } from "react"
import { Button, Divider, Group, List, Modal, NativeSelect, NumberInput, PasswordInput, SegmentedControl, Stack, Switch, Text, Title } from "@mantine/core"
import { CollectorCheck } from "@/components/CollectorCheck"
import { DataExportDialog } from "@/components/DataExportDialog"
import { PageHeader } from "@/components/PageHeader"
import { SettingRow } from "@/components/SettingRow"
import { api, isTauri, type SelfCost, type Settings, type UpdateStatus } from "@/lib/api"
import { getMotionSetting, setMotionSetting } from "@/lib/motion"
import { notifications } from "@mantine/notifications"
import { LEVEL_HINT, type AutoFixLevel } from "@/lib/scan"
import { S } from "@/lib/strings"

/** Settings save themselves; a notification confirms each save. */
export function SettingsScreen() {
  const [s, setS] = useState<Settings | null>(null)
  const timer = useRef<number | undefined>(undefined)
  const [u, setU] = useState<UpdateStatus | null>(null)
  const [exportOpen, setExportOpen] = useState(false)
  const [resetOpen, setResetOpen] = useState(false)
  const [resetting, setResetting] = useState(false)
  const [resetError, setResetError] = useState<string | null>(null)
  const [checking, setChecking] = useState(false)
  const [motionOn, setMotionOn] = useState(getMotionSetting)
  const [level, setLevel] = useState<AutoFixLevel | null>(null)
  const [left, setLeft] = useState<{ id: string; title: string }[] | null>(null)
  const [keySaved, setKeySaved] = useState<boolean | null>(null)
  const [keyDraft, setKeyDraft] = useState("")
  const [keyError, setKeyError] = useState<string | null>(null)
  const [cost, setCost] = useState<SelfCost | null>(null)
  // Lathe's own cost, looked at every 5 s while this screen is open and visible, and not at all otherwise.
  useEffect(() => {
    const look = () => { if (!document.hidden) api.getSelfCost().then(setCost, () => setCost(null)) }
    look()
    const t = window.setInterval(look, 5000)
    return () => window.clearInterval(t)
  }, [])
  useEffect(() => {
    api.getSettings().then(setS); api.getUpdateStatus().then(setU)
    api.getScanLevel().then(setLevel, () => setLevel("ask"))
    api.getClaudeKeyStatus().then(setKeySaved).catch((e) => { setKeySaved(false); setKeyError(String(e)) })
  }, [])
  const saveKey = async () => {
    setKeyError(null)
    try { await api.saveClaudeKey(keyDraft); setKeyDraft(""); setKeySaved(true) } catch (e) { setKeyError(String(e)) }
  }
  const removeKey = async () => {
    setKeyError(null)
    try { await api.clearClaudeKey(); setKeySaved(false) } catch (e) { setKeyError(String(e)) }
  }
  const resetAll = async () => {
    setResetting(true)
    setResetError(null)
    try {
      window.clearTimeout(timer.current)
      setS(await api.resetLatheSettings())
      setMotionOn(true)
      setResetOpen(false)
      notifications.show({ message: "Lathe's settings are back to their defaults." })
    } catch (e) { setResetError(e instanceof Error ? e.message : String(e)) }
    setResetting(false)
  }
  const check = async (install: boolean) => {
    setChecking(true)
    try { setU(await api.checkForUpdates(install)) } finally { setChecking(false) }
  }

  const up = (patch: Partial<Settings>) => setS((cur) => {
    if (!cur) return cur
    const next = { ...cur, ...patch }
    window.clearTimeout(timer.current)
    timer.current = window.setTimeout(() => api.saveSettings(next), 600)
    return next
  })

  if (!s) return null
  return (
    <Stack gap="lg" maw={720}>
      <PageHeader title={S.settings.settings} context="Changes save automatically." />
      <Stack gap="xs">
        <Title order={2}>{S.settings.scanning}</Title>
        <Stack gap={0}>
        <SettingRow label={S.settings.claudeApiKey} hint={keyError ?? "Kept in Windows Credential Manager for your account. It can't be shown again."} labelFor="key">
          {keySaved ? (
            <Group gap="sm" wrap="nowrap">
              <Text size="sm" c="dimmed">{S.settings.saved}</Text>
              <Button variant="default" onClick={removeKey}>{S.settings.remove}</Button>
            </Group>
          ) : (
            <Group gap="sm" wrap="nowrap">
              <PasswordInput id="key" w={240} placeholder={S.settings.skAnt} visibilityToggleButtonProps={{ tabIndex: 0, "aria-label": "Show or hide the key" }} value={keyDraft} onChange={(e) => setKeyDraft(e.currentTarget.value)} />
              <Button variant="default" disabled={!keyDraft.trim() || keySaved === null} onClick={saveKey}>{S.settings.save}</Button>
            </Group>
          )}
        </SettingRow>
        <Divider />
        {api.scanAvailable() && (
          <>
            <SettingRow label={S.settings.automaticFixes} hint={level ? LEVEL_HINT[level] : "Loading…"} labelFor="level">
              <NativeSelect id="level" w={220} disabled={level === null} value={level ?? ""} onChange={(e) => { const v = e.currentTarget.value as AutoFixLevel; setLevel(v); api.setScanLevel(v).catch((err) => notifications.show({ color: "red", message: String(err) })) }}
                data={[...(level === null ? [{ value: "", label: "Loading…" }] : []), { value: "auto", label: "Fix automatically" }, { value: "tell", label: "Fix and tell me after" }, { value: "ask", label: "Ask first" }, { value: "off", label: "Off" }]} />
            </SettingRow>
            <Divider />
            <SettingRow label={S.settings.settingsLatheLeavesAlone} hint="Fixes you undid, or chose to leave as they are">
              <Button variant="default" onClick={async () => setLeft(await api.getLeftAlone())}>{S.settings.showList}</Button>
            </SettingRow>
            <Divider />
          </>
        )}
        <SettingRow label={S.settings.restorePointBeforeChanges} labelFor="rp">
          <Switch id="rp" checked={s.restorePointFirst} onChange={(e) => up({ restorePointFirst: e.currentTarget.checked })} />
        </SettingRow>
        </Stack>
      </Stack>
      <Stack gap="xs">
        <Title order={2}>{S.settings.updates}</Title>
        <Stack gap={0}>
        <SettingRow label={S.settings.installUpdatesAutomatically} hint="Checks at each start and restarts Lathe to update" labelFor="autoupdate">
          <Switch id="autoupdate" checked={s.autoUpdate} onChange={(e) => up({ autoUpdate: e.currentTarget.checked })} />
        </SettingRow>
        <Divider />
        <SettingRow label={S.settings.checkForUpdates} hint={u ? `Version ${u.current}${u.message ? `. ${u.message}` : ""}` : undefined}>
          <Group gap="sm" wrap="nowrap">
            {u?.canInstall && <Button variant="default" disabled={checking} onClick={() => check(true)}>{S.settings.installNow}</Button>}
            <Button variant="default" loading={checking} onClick={() => check(false)}>{S.settings.checkNow}</Button>
          </Group>
        </SettingRow>
        </Stack>
      </Stack>
      <Stack gap="xs">
        <Title order={2}>{S.settings.thisPc}</Title>
        <Stack gap={0}>
        <SettingRow label={S.settings.startWithWindows} hint="Off by default. Adds one startup entry for you only; it is in the change log and in Task Manager too" labelFor="startup">
          <Switch id="startup" checked={s.startWithWindows} onChange={(e) => up({ startWithWindows: e.currentTarget.checked })} />
        </SettingRow>
        <Divider />
        <SettingRow label={S.settings.gameWatcher} hint="Applies a game's profile when it starts" labelFor="watcher">
          <Switch id="watcher" checked={s.gameWatcher} onChange={(e) => up({ gameWatcher: e.currentTarget.checked })} />
        </SettingRow>
        <Divider />
        <SettingRow label={S.settings.animations} hint="Page transitions and counting numbers. Always off when Windows asks for reduced motion." labelFor="motion">
          <Switch id="motion" checked={motionOn} onChange={(e) => { setMotionOn(e.currentTarget.checked); setMotionSetting(e.currentTarget.checked) }} />
        </SettingRow>
        <Divider />
        <SettingRow label={S.settings.temperatureUnit} hint="Applies to Overview. The fan screen stays in °C, because its targets are set in °C.">
          <SegmentedControl size="xs" aria-label={S.settings.temperatureUnit} value={s.tempUnit} onChange={(v) => { setTempUnit(v as TempUnit); up({ tempUnit: v as Settings["tempUnit"] }) }} data={[{ value: "C", label: "°C" }, { value: "F", label: "°F" }]} />
        </SettingRow>
        <Divider />
        <SettingRow label={S.settings.sensorRefresh} labelFor="refresh">
          <NumberInput id="refresh" w={120} suffix=" ms" min={250} max={5000} step={250} value={s.refreshMs} onChange={(v) => up({ refreshMs: Number(v) || 1000 })} />
        </SettingRow>
        <Divider />
        <SettingRow label={S.settings.whatLatheUses} hint={cost ? `${cost.sample ? "Sample, not measured. " : ""}Lathe and its web view, ${cost.processes} processes. Memory is an upper estimate, because the web view's processes share some of it. Budget while idle: ${cost.memoryBudgetMb} MB and ${cost.cpuBudgetPercent}% of one core.` : "Not available"}>
          {cost && (
            <Text size="sm" ff="monospace" c={cost.overBudget ? "red" : undefined}>
              {cost.memoryMb} MB · {cost.cpuPercent === null ? "measuring" : `${cost.cpuPercent.toFixed(1)}% CPU`}
            </Text>
          )}
        </SettingRow>
        <Divider />
        <SettingRow label={S.settings.whatLatheCanRead} hint="Runs each scan step once and lists what it could and could not read on this PC. Nothing is changed, sent or saved.">
          <CollectorCheck run={api.scanSelfTest} />
        </SettingRow>
        {isTauri() && (
          <>
            <Divider />
            <SettingRow label={S.settings.yourData} hint="Your scan history and the last scan's findings as a file you can keep. You read it first; nothing is sent.">
              <Button variant="default" size="xs" onClick={() => setExportOpen(true)}>{S.settings.exportYourData}</Button>
            </SettingRow>
          </>
        )}
        <Divider />
        <SettingRow label={S.settings.resetLatheSSettings2} hint="Puts the restore-point box, temperature unit, sensor refresh and animations back to how they came. Nothing in Windows changes, and Start with Windows, the game watcher and updates stay as they are.">
          <Button variant="default" size="xs" onClick={() => { setResetError(null); setResetOpen(true) }}>{S.settings.resetToDefaults}</Button>
        </SettingRow>
        </Stack>
      </Stack>
      <Modal opened={resetOpen} onClose={() => setResetOpen(false)} title={<Text fw={600}>{S.settings.resetLatheSSettings}</Text>}>
        <Stack gap="sm">
          <Text size="sm">{S.settings.theseGoBackTo}</Text>
          <Text size="sm" c="dimmed">{S.settings.nothingInWindowsIs}</Text>
          {resetError && <Text size="sm" c="red" role="alert">Couldn't reset: {resetError}</Text>}
          <Group justify="flex-end">
            <Button variant="subtle" color="gray" onClick={() => setResetOpen(false)}>{S.settings.cancel}</Button>
            <Button onClick={resetAll} loading={resetting}>{S.settings.resetSettings}</Button>
          </Group>
        </Stack>
      </Modal>
      <SelfCheck />
      <Modal opened={!!left} onClose={() => setLeft(null)} title={<Text fw={600}>{S.settings.settingsLatheLeavesAlone}</Text>}>
        {left?.length ? <List size="sm" spacing="xs">{left.map((l) => <List.Item key={l.id}>{l.title}</List.Item>)}</List> : <Text size="sm" c="dimmed">{S.settings.nothingYetAFix}</Text>}
      </Modal>
      <DataExportDialog opened={exportOpen} onClose={() => setExportOpen(false)} getText={api.dataExportText} onSave={api.dataExportSave} />
    </Stack>
  )
}
