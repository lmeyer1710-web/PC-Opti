import { useEffect, useRef, useState } from "react"
import { Button, Divider, Group, NumberInput, PasswordInput, SegmentedControl, Stack, Switch, Text } from "@mantine/core"
import { PageHeader } from "@/components/PageHeader"
import { SettingRow } from "@/components/SettingRow"
import { api, type Settings, type UpdateStatus } from "@/lib/api"

/** Settings save themselves; a notification confirms each save. */
export function SettingsScreen() {
  const [s, setS] = useState<Settings | null>(null)
  const timer = useRef<number | undefined>(undefined)
  const [u, setU] = useState<UpdateStatus | null>(null)
  const [checking, setChecking] = useState(false)
  const [keySaved, setKeySaved] = useState<boolean | null>(null)
  const [keyDraft, setKeyDraft] = useState("")
  const [keyError, setKeyError] = useState<string | null>(null)
  useEffect(() => {
    api.getSettings().then(setS); api.getUpdateStatus().then(setU)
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
      <PageHeader title="Settings" context="Changes save automatically." />
      <Stack gap={0}>
        <SettingRow label="Start with Windows" labelFor="startup">
          <Switch id="startup" checked={s.startWithWindows} onChange={(e) => up({ startWithWindows: e.currentTarget.checked })} />
        </SettingRow>
        <Divider />
        <SettingRow label="Game watcher" hint="Applies a game's profile when it starts" labelFor="watcher">
          <Switch id="watcher" checked={s.gameWatcher} onChange={(e) => up({ gameWatcher: e.currentTarget.checked })} />
        </SettingRow>
        <Divider />
        <SettingRow label="Install updates automatically" hint="Checks at each start and restarts PC-Opti to update" labelFor="autoupdate">
          <Switch id="autoupdate" checked={s.autoUpdate} onChange={(e) => up({ autoUpdate: e.currentTarget.checked })} />
        </SettingRow>
        <Divider />
        <SettingRow label="Check for updates" hint={u ? `Version ${u.current}${u.message ? `. ${u.message}` : ""}` : undefined}>
          <Group gap="sm" wrap="nowrap">
            {u?.canInstall && <Button variant="default" disabled={checking} onClick={() => check(true)}>Install now</Button>}
            <Button variant="default" loading={checking} onClick={() => check(false)}>Check now</Button>
          </Group>
        </SettingRow>
        <Divider />
        <SettingRow label="Restore point before changes" labelFor="rp">
          <Switch id="rp" checked={s.restorePointFirst} onChange={(e) => up({ restorePointFirst: e.currentTarget.checked })} />
        </SettingRow>
        <Divider />
        <SettingRow label="Temperature unit">
          <SegmentedControl size="xs" aria-label="Temperature unit" value={s.tempUnit} onChange={(v) => up({ tempUnit: v as Settings["tempUnit"] })} data={[{ value: "C", label: "°C" }, { value: "F", label: "°F" }]} />
        </SettingRow>
        <Divider />
        <SettingRow label="Sensor refresh" labelFor="refresh">
          <NumberInput id="refresh" w={120} suffix=" ms" min={250} max={5000} step={250} value={s.refreshMs} onChange={(v) => up({ refreshMs: Number(v) || 1000 })} />
        </SettingRow>
        <Divider />
        <SettingRow label="Claude API key" hint={keyError ?? "Kept in Windows Credential Manager for your account. It can't be shown again."} labelFor="key">
          {keySaved ? (
            <Group gap="sm" wrap="nowrap">
              <Text size="sm" c="dimmed">Saved</Text>
              <Button variant="default" onClick={removeKey}>Remove</Button>
            </Group>
          ) : (
            <Group gap="sm" wrap="nowrap">
              <PasswordInput id="key" w={240} placeholder="sk-ant-…" value={keyDraft} onChange={(e) => setKeyDraft(e.currentTarget.value)} />
              <Button variant="default" disabled={!keyDraft.trim() || keySaved === null} onClick={saveKey}>Save</Button>
            </Group>
          )}
        </SettingRow>
      </Stack>
    </Stack>
  )
}
