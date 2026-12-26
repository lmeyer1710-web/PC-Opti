import { useState, type ReactNode } from "react"
import { Alert, Anchor, Button, Collapse, Group, Stack, Table, Text, Title } from "@mantine/core"
import { isTauri } from "@/lib/api"
import { IgnoreForm } from "@/components/IgnoreForm"
import { WrongForm } from "@/components/WrongForm"
import { IgnoredList } from "@/components/IgnoredList"
import { CrashCards } from "@/components/CrashCards"
import { ScanExtras } from "@/components/ScanExtras"
import { Metric } from "@/components/Metric"
import { PageHeader } from "@/components/PageHeader"
import { FindingBadge, OpinionBadge, VerdictBadge } from "@/components/ScanBadges"
import { ScanRow, type RowModel } from "@/components/ScanRow"
import { workLines } from "@/lib/showWork"
import type { CrashGroup } from "@/lib/crashes"
import type { AutoFixLevel, Opinion, ScanArea, ScanFinding, ScanReport } from "@/lib/scan"

const plural = (n: number, w: string) => `${n} ${w}${n === 1 ? "" : "s"}`
const fixes = (n: number) => (n === 1 ? "1 fix" : `${n} fixes`)

export interface ScanResultsProps {
  report: ScanReport
  level: AutoFixLevel
  onReview: (fixes: ScanFinding[]) => void
  onRescan: () => void
  onUndo: (id: string) => void
  onUndoAll: (ids: string[]) => void
  onSteps: (o: Opinion) => void
  onRetryClaude: () => void
  onOpenSettings: () => void
  onResume: () => void
  onSaveGood: () => void
  onShowReport: () => void
  /** Opens the fuller report (Markdown or HTML). Only the desktop app can build it, so the browser leaves this out. */
  onShowFullReport?: () => void
  /** Crashes grouped by program, from the same scan. */
  crashes?: CrashGroup[]
  /** Ignore an open finding with a reason. Only given where the app can save it (the desktop app). */
  onIgnore?: (id: string, reason: string, revisitOn: string | null) => Promise<void>
  /** Says a finding was wrong, with a reason. Desktop app only; the browser leaves it out. */
  onReportWrong?: (id: string, reason: string) => Promise<void>
  onUnignore?: (id: string) => void
}

interface Section { name: string; note: string; rows: RowModel[] }

const asOf = (f: ScanFinding) => f.changes.map((c) => `${c.target}: ${c.from} → ${c.to}`)

/** The results of a full scan: numbers, then Claude's opinion, then what the rules found by area. */
export function ScanResults(p: ScanResultsProps) {
  const { report: r } = p
  const [open, setOpen] = useState<Set<string>>(new Set())
  const [more, setMore] = useState<Set<string>>(new Set())
  const isSel = (f: ScanFinding) => f.state === "open" && (f.handling === "auto" || f.handling === "ask")
  const [picked, setPicked] = useState<Set<string>>(() => new Set(r.findings.filter((f) => isSel(f) && (f.severity === "problem" || f.handling === "auto")).map((f) => f.id)))
  const flip = (s: Set<string>, id: string) => { const n = new Set(s); if (n.has(id)) n.delete(id); else n.add(id); return n }

  const findingRow = (f: ScanFinding): RowModel => {
    const done = f.state === "fixed" || f.state === "fixed-auto"
    const c = f.changes[0]
    const restart = f.restart ? ". Takes effect after a restart." : ""
    const line = f.state === "put-back" ? "The new value did not stick, so the old one was restored."
      : f.state === "waiting" && c ? `${c.target}: ${c.from} → ${c.to} once the game closes.`
      : done && c ? `${c.target}: ${c.from} → ${c.to}${restart}` : f.line
    return {
      id: f.id, title: f.title, line, badge: <FindingBadge finding={f} />, why: f.why,
      parts: [{ head: "What the scan read", items: f.evidence }, { head: "How Lathe decided", items: workLines(f.work) }, ...(f.changes.length ? [{ head: done ? "What changed" : "What the fix changes", items: asOf(f) }] : [])],
      extra: f.state === "open" && (p.onIgnore || p.onReportWrong) ? (
        <Stack gap="xs">
          {p.onIgnore && <IgnoreForm title={f.title} onIgnore={(reason, date) => p.onIgnore!(f.id, reason, date)} />}
          {p.onReportWrong && <WrongForm title={f.title} onReport={(reason) => p.onReportWrong!(f.id, reason)} />}
        </Stack>
      ) : undefined,
      selectable: isSel(f), selected: picked.has(f.id), onSelect: () => setPicked((s) => flip(s, f.id)),
      action: done ? { label: "Undo", aria: `Undo: ${f.title}`, onClick: () => p.onUndo(f.id) }
        : f.state === "waiting" ? { label: "Leave as is", aria: `Leave as is: ${f.title}`, onClick: () => p.onUndo(f.id) } : undefined,
    }
  }
  const opinionRow = (o: Opinion): RowModel => ({
    id: o.id, title: o.title, line: o.line, badge: <OpinionBadge confidence={o.confidence} />, why: o.why,
    parts: [{ head: "Evidence", items: o.evidence }, { head: "What doesn't fit", items: o.doesntFit }, { head: "What would change this answer", items: o.wouldChange }],
    action: { label: "Show steps", aria: `Show steps: ${o.title}`, onClick: () => p.onSteps(o) },
  })

  const built: Section[] = []
  if (r.outcomes.length) built.push({ name: "Did it work?", note: "The same check, before and after", rows: r.outcomes.map((o) => ({
    id: o.id, title: o.title, line: o.line, badge: <VerdictBadge verdict={o.verdict} />, why: o.why, parts: [],
    action: o.undoable ? { label: "Undo", aria: `Undo: ${o.title}`, onClick: () => p.onUndo(o.id) } : undefined })) })
  if (r.claude === "ok" && r.opinions.length) built.push({ name: "Claude's opinion", note: "Based on the findings below. It can be wrong.", rows: r.opinions.map(opinionRow) })
  const auto = r.findings.filter((f) => f.state === "fixed-auto" || f.state === "put-back" || f.state === "waiting")
  if (auto.length) built.push({ name: auto.every((f) => f.state === "waiting") ? "Will be fixed automatically" : "Fixed automatically", note: "Wrong settings, not proven causes", rows: auto.map(findingRow) })
  for (const area of ["Network", "Stability", "Settings"] as ScanArea[]) {
    const rows = r.findings.filter((f) => f.area === area && !auto.includes(f))
    if (rows.length) built.push({ name: area, note: "Found by rules", rows: rows.map(findingRow) })
  }

  const left = r.findings.filter((f) => f.state === "open")
  const count = (s: ScanFinding["severity"]) => left.filter((f) => f.severity === s).length
  const context = [`Last full scan ${r.scannedAt}`, count("problem") && plural(count("problem"), "problem"), count("warn") && `${count("warn")} worth fixing`, r.unchecked.length && `${r.unchecked.length} not checked`].filter(Boolean).join(" · ")
  const chosen = r.findings.filter((f) => isSel(f) && picked.has(f.id))
  const fixedAuto = r.findings.filter((f) => f.state === "fixed-auto")

  let banner: { title: string; text: string; action: string; run: () => void } | null = null
  if (r.claude === "off" && !r.outcomes.length) banner = { title: "Scanned without Claude", text: "Nothing was sent. These findings come from rules.", action: "Ask Claude now", run: p.onRetryClaude }
  if (r.claude === "failed") banner = { title: "Claude didn't answer", text: "The findings below come from rules and are complete. Only the opinion is missing.", action: "Try again", run: p.onRetryClaude }
  if (r.claude === "nokey") banner = { title: "Everything here was found without Claude", text: "Add a Claude API key to also get likely causes, ranked and explained.", action: "Open Settings", run: p.onOpenSettings }
  if (p.level === "tell" && fixedAuto.length) banner = { title: `Fixed ${plural(fixedAuto.length, "thing")} for you`, text: "Each one is listed below with its old and new value. Undo any of them.", action: "Undo all", run: () => p.onUndoAll(fixedAuto.map((f) => f.id)) }
  if (r.gameRunning && auto.some((f) => f.state === "waiting")) banner = { title: `${fixes(auto.filter((f) => f.state === "waiting").length)} waiting for your game to close`, text: "Lathe does not change settings while a game is running.", action: "Game closed", run: p.onResume }
  if (r.unchecked.length > 1) banner = { title: `${r.unchecked.length} checks could not be read`, text: "A check that could not be read is never counted as passed. The list is at the bottom of this page.", action: "Show which", run: () => setMore((s) => new Set(s).add("unchecked")) }
  if (auto.some((f) => f.state === "put-back")) banner = { title: "One automatic fix was put back", text: "Windows did not keep the new value, so Lathe restored the old one. Nothing is half changed.", action: "Undo all", run: () => p.onUndoAll(fixedAuto.map((f) => f.id)) }

  const drawers: { id: string; label: string; body: ReactNode }[] = [
    ...(r.changes.length ? [{ id: "changes", label: `What changed before this started (${r.changes.length})`, body: <NoteTable rows={r.changes.map((c) => [c.when, c.what])} /> }] : []),
    ...(r.unchecked.length ? [{ id: "unchecked", label: `${r.unchecked.length} could not be checked`, body: <NoteTable rows={r.unchecked.map((u) => [u.what, u.reason])} /> }] : []),
  ]
  const healthy = r.findings.length === 0 && r.outcomes.length === 0

  return (
    <Stack gap="xl" maw={1100}>
      <PageHeader
        title="Health check"
        context={context}
        actions={<>
          <Button variant="default" onClick={p.onRescan}>Scan again</Button>
          {chosen.length > 0 && <Button onClick={() => p.onReview(chosen)}>Review {fixes(chosen.length)}</Button>}
        </>}
      />
      {banner && (
        <Alert variant="default" title={banner.title}>
          <Group justify="space-between" wrap="nowrap" align="center"><Text size="sm">{banner.text}</Text><Button size="xs" variant="subtle" onClick={banner.run}>{banner.action}</Button></Group>
        </Alert>
      )}
      {r.fixNotes && r.fixNotes.length > 0 && (
        <Alert variant="default" title="About the fixes">
          <Stack gap={4}>{r.fixNotes.map((n, i) => <Text key={i} size="sm">{n}</Text>)}</Stack>
        </Alert>
      )}
      <Group gap={56}>
        <Metric value={r.wifiDrops} label="Wi-Fi drops in 7 days" />
        <Metric value={r.blueScreens} label={r.blueScreens == null ? "Blue screens: could not be read" : "Blue screens in 30 days"} />
        <Metric value={r.passed} label="Checks passed" />
        <Metric value={r.notEvaluated} label="Collected, not evaluated" />
      </Group>
      {healthy && (
        <Stack gap="sm" maw={720}>
          <Text size="lg">Nothing wrong found. If trouble comes back, scan again soon after, while the logs are fresh.</Text>
          <Group gap="md"><Button variant="default" onClick={p.onSaveGood}>Remember this as a good state</Button><Text size="sm" c="dimmed">Later scans will show what changed since today.</Text></Group>
        </Stack>
      )}
      {built.map((s) => (
        <Stack key={s.name} gap="xs">
          <Group justify="space-between" align="baseline" px="md"><Title order={2}>{s.name}</Title><Text size="sm" c="dimmed">{s.note}</Text></Group>
          <Table layout="fixed" highlightOnHover={false}>
            <Table.Tbody>{s.rows.map((row) => <ScanRow key={row.id} row={row} open={open.has(row.id)} onToggle={() => setOpen((o) => flip(o, row.id))} />)}</Table.Tbody>
          </Table>
        </Stack>
      ))}
      {p.onUnignore && <IgnoredList ignored={r.ignored ?? []} reappeared={r.reappeared} onUnignore={p.onUnignore} />}
      <CrashCards groups={p.crashes ?? []} sample={!isTauri()} />
      <ScanExtras />
      <Stack gap="sm">
        {drawers.map((d) => (
          <Stack key={d.id} gap="xs">
            <Anchor size="sm" component="button" w="fit-content" aria-expanded={more.has(d.id)} onClick={() => setMore((m) => flip(m, d.id))}>{d.label}</Anchor>
            <Collapse expanded={more.has(d.id)}>{d.body}</Collapse>
          </Stack>
        ))}
        <Anchor size="sm" component="button" w="fit-content" onClick={p.onShowReport}>Support report</Anchor>
        {p.onShowFullReport && <Anchor size="sm" component="button" w="fit-content" onClick={p.onShowFullReport}>Full report (Markdown or HTML)</Anchor>}
      </Stack>
    </Stack>
  )
}

function NoteTable({ rows }: { rows: string[][] }) {
  return (
    <Table layout="fixed" highlightOnHover={false} maw={760}>
      <Table.Tbody>{rows.map(([a, b]) => <Table.Tr key={a}><Table.Td w={200}><Text size="sm">{a}</Text></Table.Td><Table.Td><Text size="sm" c="dimmed">{b}</Text></Table.Td></Table.Tr>)}</Table.Tbody>
    </Table>
  )
}
