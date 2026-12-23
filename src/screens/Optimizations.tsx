import { Reveal } from "@/components/Reveal"
import { RowAction } from "@/components/RowAction"
import { notifications } from "@mantine/notifications"
import { Check } from "lucide-react"
import { Fragment, useEffect, useMemo, useState } from "react"
import { Affix, Anchor, Button, Space, Checkbox, Collapse, Group, SegmentedControl, Stack, Table, Text, TextInput, UnstyledButton } from "@mantine/core"
import { ChangeDialog, type ConfirmOptions } from "@/components/ChangeDialog"
import { ChangeList } from "@/components/ChangeList"
import { PageHeader } from "@/components/PageHeader"
import { RiskBadge } from "@/components/Severity"
import { StartupTable } from "@/components/StartupTable"
import { api, needsConfirmation, type Category, type Tweak } from "@/lib/api"
import type { StartupItem, StartupList } from "@/lib/startup"
import { canReset, resettable, unloggedNote, type UnloggedValue } from "@/lib/unlogged"

const order: Category[] = ["Power", "GPU / NVIDIA", "CPU / AMD", "Network", "Windows services", "Visual effects"]
type Filter = "all" | "recommended" | "applied"

export function Optimizations() {
  const [tweaks, setTweaks] = useState<Tweak[]>([])
  const [selected, setSelected] = useState<Set<string>>(new Set())
  const [filter, setFilter] = useState<Filter>("all")
  const [query, setQuery] = useState("")
  const [open, setOpen] = useState<string | null>(null)
  const [confirming, setConfirming] = useState(false)
  const [reverting, setReverting] = useState<Tweak | null>(null)
  const [view, setView] = useState<"tweaks" | "startup">("tweaks")
  const [startup, setStartup] = useState<StartupList | null>(null)
  const [switching, setSwitching] = useState<StartupItem | null>(null)
  const [busy, setBusy] = useState<string | null>(null)

  const load = () => api.getTweaks().then(setTweaks).catch((e) => notifications.show({ color: "red", title: "Couldn't read the settings", message: String(e) }))
  useEffect(() => { load() }, [])
  const loadStartup = () => api.getStartupItems().then(setStartup).catch((e) => notifications.show({ color: "red", title: "Couldn't read the startup list", message: String(e) }))
  useEffect(() => { if (view === "startup") loadStartup() }, [view])
  const setStartupItem = async (item: StartupItem, enabled: boolean) => {
    setBusy(item.id)
    try {
      await api.setStartupItem(item, enabled)
      notifications.show({ title: `${enabled ? "Switched on" : "Switched off"}: ${item.name}`, message: "It takes effect the next time you sign in. Revert it from Restore & log." })
    } catch (e) {
      notifications.show({ color: "red", title: `Couldn't change ${item.name}`, message: String(e) })
    } finally { setBusy(null); await loadStartup() }
  }
  const [resetting, setResetting] = useState<Tweak | null>(null)
  // Applied tweaks whose setting Lathe did not make: no log entry, so nothing to undo. Keyed by tweak id.
  const [unlogged, setUnlogged] = useState<Record<string, UnloggedValue[]>>({})

  useEffect(() => {
    let live = true
    const on = tweaks.filter((t) => t.status === "applied")
    Promise.all(on.map((t) => api.getUnloggedTweak(t.id).then((v) => [t.id, v] as const, () => [t.id, []] as const)))
      .then((pairs) => { if (live) setUnlogged(Object.fromEntries(pairs.filter(([, v]) => v.length))) })
    return () => { live = false }
  }, [tweaks])

  // A tweak with advice and no change made yet is shown as advice, with no checkbox. One that is already applied keeps its Revert.
  const available = tweaks.filter((t) => t.status !== "unavailable" && !(t.advice && t.status !== "applied"))
  const adviceOnly = tweaks.filter((t) => t.status !== "unavailable" && t.advice && t.status !== "applied")
  const unavailable = tweaks.filter((t) => t.status === "unavailable")
  const q = query.trim().toLowerCase()
  const visible = available.filter((t) =>
    (filter === "all" || (filter === "recommended" ? t.recommended : t.status === "applied")) &&
    (!q || `${t.name} ${t.summary} ${t.changes.map((c) => c.target).join(" ")}`.toLowerCase().includes(q)))
  const chosen = useMemo(() => available.filter((t) => selected.has(t.id)), [available, selected])
  const recOpen = available.filter((t) => t.recommended && t.status === "not-applied")
  const applied = available.filter((t) => t.status === "applied").length

  const toggle = (id: string) => setSelected((s) => { const n = new Set(s); if (n.has(id)) n.delete(id); else n.add(id); return n })

  const apply = async (opts: ConfirmOptions) => {
    await api.applyTweaks(chosen.map((t) => t.id), opts)
    setSelected(new Set())
    await load()
  }
  // Changes that need no confirmation window still honour Settings > "Restore point before changes".
  const applyWithoutDialog = async () => {
    try {
      const { restorePointFirst } = await api.getSettings()
      await apply({ createRestorePoint: restorePointFirst, onProgress: () => {} })
    } catch (e) {
      notifications.show({ color: "red", title: "Nothing was changed", message: String(e instanceof Error ? e.message : e), autoClose: false })
    }
  }
  const onApply = () => (chosen.some(needsConfirmation) ? setConfirming(true) : void applyWithoutDialog())

  const views = <SegmentedControl size="xs" w="fit-content" aria-label="Optimizations view" value={view} onChange={(v) => setView(v as "tweaks" | "startup")} data={[{ value: "tweaks", label: "Settings" }, { value: "startup", label: "Startup" }]} />

  if (view === "startup") {
    return (
      <Stack gap="lg" maw={1100}>
        <PageHeader title="Optimizations" context={startup ? `${startup.running} programs start with Windows · ${startup.switchedOff} switched off · Impact is Windows' own label` : "Reading the startup list"} />
        {views}
        {startup && <StartupTable list={startup} busy={busy} onToggle={(i, on) => (on ? setStartupItem(i, true) : setSwitching(i))} />}
        <ChangeDialog
          opened={!!switching}
          onClose={() => setSwitching(null)}
          title={`Switch off ${switching?.name ?? ""} at startup`}
          description="Lathe turns the entry off and keeps it, so you can switch it back on. It takes effect the next time you sign in."
          changes={switching ? [{ kind: "startup", target: `Startup: ${switching.name}`, from: "Starts with Windows", to: "Switched off" }] : []}
          confirmLabel="Switch off"
          restorePointOption={false}
          onConfirm={async () => { if (switching) await setStartupItem(switching, false) }}
        />
      </Stack>
    )
  }

  return (
    <Stack gap="lg" maw={1100}>
      <PageHeader
        title="Optimizations"
        context={`${applied} of ${available.length} applied${chosen.length === 0 ? " · Select tweaks to apply" : ""}`}
      />
      {views}

      <Group justify="space-between">
        <Group gap="md">
          <SegmentedControl
            size="xs"
            value={filter}
            onChange={(v) => setFilter(v as Filter)}
            data={[{ value: "all", label: "All" }, { value: "recommended", label: "Recommended" }, { value: "applied", label: "Applied" }]}
          />
          {recOpen.length > 0 && <Anchor size="sm" component="button" onClick={() => setSelected(new Set(recOpen.map((t) => t.id)))}>Select the {recOpen.length} recommended</Anchor>}
        </Group>
        <TextInput size="xs" w={260} placeholder="Search names and registry keys" aria-label="Search optimizations" value={query} onChange={(e) => setQuery(e.currentTarget.value)} />
      </Group>

      <Table layout="fixed">
        <colgroup><col style={{ width: 44 }} /><col /><col style={{ width: 140 }} /><col style={{ width: 160 }} /></colgroup>
        <Table.Tbody>
          {visible.length === 0 && <Table.Tr><Table.Td><Text size="sm" c="dimmed">Nothing matches.</Text></Table.Td></Table.Tr>}
          {order.map((cat) => {
            const rows = visible.filter((t) => t.category === cat)
            if (!rows.length) return null
            return (
              <Fragment key={cat}>
                <Table.Tr>
                  <Table.Td colSpan={4} pt="lg" pb="xs"><Text size="sm" fw={600}>{cat}</Text></Table.Td>
                </Table.Tr>
                {rows.map((t) => {
                  const isOpen = open === t.id
                  const done = t.status === "applied"
                  return (
                    <Fragment key={t.id}>
                      <Table.Tr>
                        <Table.Td>
                          {done
                            ? <Reveal transition="pop" duration={320}><Check size={16} aria-label={`${t.name} is applied`} color="var(--mantine-color-green-5)" /></Reveal>
                            : <Checkbox aria-label={`Select ${t.name}`} checked={selected.has(t.id)} onChange={() => toggle(t.id)} />}
                        </Table.Td>
                        <Table.Td>
                          <UnstyledButton onClick={() => setOpen(isOpen ? null : t.id)} aria-expanded={isOpen}>
                            <Text size="sm">{t.name}</Text>
                          </UnstyledButton>
                          {!isOpen && <Text size="xs" c="dimmed" truncate="end">{unlogged[t.id] ? unloggedNote : t.summary}</Text>}
                        </Table.Td>
                        <Table.Td><RiskBadge risk={t.risk} /></Table.Td>
                        <Table.Td ta="right">
                          {done ? (
                            <Group gap="xs" justify="flex-end" wrap="nowrap">
                              <Text size="sm" c="dimmed">Applied</Text>
                              {unlogged[t.id]
                                ? canReset(unlogged[t.id]) && <RowAction aria-label={`Reset ${t.name} to the Windows default`} onClick={() => setResetting(t)}>Reset</RowAction>
                                : <RowAction onClick={() => setReverting(t)}>Revert</RowAction>}
                            </Group>
                          ) : null}
                        </Table.Td>
                      </Table.Tr>
                      {isOpen && (
                        <Table.Tr>
                          <Table.Td />
                          <Table.Td colSpan={3} pb="md">
                            <Collapse expanded>
                              <Text size="sm" c="dimmed" mb="xs">{t.summary}</Text>
                              {unlogged[t.id] ? (
                                <Stack gap={2}>
                                  <Text size="sm">{unloggedNote}</Text>
                                  {unlogged[t.id].map((v) => (
                                    <Text key={v.target} size="sm" c="dimmed">{v.target}: now {v.current}{v.default === null ? ", the Windows default is not known, so nothing is offered" : `, the Windows default is ${v.default}`}</Text>
                                  ))}
                                </Stack>
                              ) : <ChangeList changes={t.changes} />}
                            </Collapse>
                          </Table.Td>
                        </Table.Tr>
                      )}
                    </Fragment>
                  )
                })}
              </Fragment>
            )
          })}
        </Table.Tbody>
      </Table>

      {adviceOnly.length > 0 && (
        <Stack gap="xs">
          <Text size="sm" fw={600}>Advice only, no change</Text>
          <Text size="xs" c="dimmed">Lathe does not change these because the evidence does not show a gain.</Text>
          {adviceOnly.map((t) => (
            <Text key={t.id} size="sm"><Text size="sm" component="span" fw={600}>{t.name}.</Text> <Text size="sm" component="span" c="dimmed">{t.advice}</Text></Text>
          ))}
        </Stack>
      )}

      {unavailable.length > 0 && (
        <Text size="sm" c="dimmed">
          Not available on this PC: {unavailable.map((t) => `${t.name} (${t.unavailableReason?.replace(/\.$/, "").toLowerCase()})`).join("; ")}.
        </Text>
      )}

      <ChangeDialog
        opened={confirming}
        onClose={() => setConfirming(false)}
        title={`Apply ${chosen.length} optimizations`}
        description="Each change is logged and can be reverted from Restore & log."
        changes={chosen.flatMap((t) => t.changes)}
        confirmLabel={`Apply ${chosen.length}`}
        onConfirm={apply}
      />
      <ChangeDialog
        opened={!!reverting}
        onClose={() => setReverting(null)}
        title={`Revert ${reverting?.name ?? ""}`}
        changes={(reverting?.changes ?? []).map((c) => ({ ...c, from: c.to, to: c.from }))}
        confirmLabel="Revert"
        onConfirm={async (opts) => {
          if (!reverting) return
          if (opts.createRestorePoint) { opts.onProgress(0, 2, "Creating restore point"); await api.createRestorePoint(`Before reverting ${reverting.name}`) }
          opts.onProgress(1, 2, "Reverting")
          await api.revertTweak(reverting.id)
          await load()
        }}
      />
      <ChangeDialog
        opened={!!resetting}
        onClose={() => setResetting(null)}
        title={`Reset ${resetting?.name ?? ""} to the Windows default`}
        description="Lathe did not set this. Resetting replaces each value below with the Windows default. It is written to the log and can be undone."
        changes={resettable(resetting ? unlogged[resetting.id] ?? [] : []).map((v) => ({ kind: "registry" as const, target: v.target, from: v.current, to: v.default ?? "" }))}
        confirmLabel="Reset to the Windows default"
        onConfirm={async (opts) => {
          if (!resetting) return
          if (opts.createRestorePoint) { opts.onProgress(0, 2, "Creating restore point"); await api.createRestorePoint(`Before resetting ${resetting.name}`) }
          opts.onProgress(1, 2, "Resetting")
          const n = await api.resetTweakToDefault(resetting.id)
          notifications.show({ message: `Reset ${n} ${n === 1 ? "value" : "values"} to the Windows default. It is in the log and can be undone.` })
          await load()
        }}
      />
      {chosen.length > 0 && (
        <>
          <Space h="xl" />
          <Affix position={{ bottom: 0, left: 216, right: 0 }}>
            <Group justify="space-between" px="xl" py="sm" bg="dark.6" bd="1px solid var(--mantine-color-dark-4)">
              <Text size="sm">{chosen.length} selected</Text>
              <Button onClick={onApply}>Apply {chosen.length} selected</Button>
            </Group>
          </Affix>
        </>
      )}
    </Stack>
  )
}
