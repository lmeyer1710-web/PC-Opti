import { Reveal } from "@/components/Reveal"
import { RowAction } from "@/components/RowAction"
import { useEffect, useRef, useState } from "react"
import { Alert, Anchor, Button, Collapse, Group, Popover, Stack, Table, Text } from "@mantine/core"
import { useDisclosure } from "@mantine/hooks"
import { notifications } from "@mantine/notifications"
import { FeedbackList, type FeedbackEntry } from "@/components/FeedbackList"
import { SupportReportDialog } from "@/components/SupportReportDialog"
import { ChangeDialog } from "@/components/ChangeDialog"
import { PcFacts } from "@/components/PcFacts"
import { PageHeader } from "@/components/PageHeader"
import { SeverityBadge } from "@/components/Severity"
import type { CrashGroup } from "@/lib/crashes"
import { hasStartedScan, markScanStarted } from "@/lib/firstScan"
import { api, isTauri, type FirstScanItem, type HealthFinding, type Severity } from "@/lib/api"
import { ClaudePreview } from "@/components/ClaudePreview"
import { ReportDialog } from "@/components/ReportDialog"
import { FirstScanGuide } from "@/components/FirstScanGuide"
import { ScanOptions } from "@/components/ScanOptions"
import { WindowsSupportCard } from "@/components/WindowsSupportCard"
import { ScanProgress } from "@/components/ScanProgress"
import { ScanResults } from "@/components/ScanResults"
import { StepsDialog } from "@/components/StepsDialog"
import { focusParam, go } from "@/lib/nav"
import { stepNames, type AutoFixLevel, type Opinion, type ScanFinding, type ScanOptions as Options, type ScanReport } from "@/lib/scan"

const order: Severity[] = ["problem", "warn", "info"]

type Mode = "quick" | "options" | "scanning" | "results"

export function Health() {
  const [mode, setMode] = useState<Mode>("quick")
  const desktop = isTauri()
  // In the desktop app the key is really stored, so its state has to be asked for; the browser sample always has one.
  const [keySaved, setKeySaved] = useState<boolean | null>(desktop ? null : true)
  useEffect(() => { if (desktop) api.getClaudeKeyStatus().then(setKeySaved, () => setKeySaved(false)) }, [desktop])
  // The saved choice lives in the app itself on the desktop, so it is asked for there.
  const [level, setLevel] = useState<AutoFixLevel | null>(null)
  // Until the saved choice is known nothing is shown as chosen; if it cannot be read, the safe choice is shown.
  useEffect(() => { api.getScanLevel().then(setLevel, () => setLevel("ask")) }, [])
  // Crash groups come from the same scan; if they cannot be read the section just stays out.
  useEffect(() => { if (mode === "results") api.getCrashGroups().then(setCrashes, () => setCrashes([])) }, [mode])
  const [plan, setPlan] = useState<FirstScanItem[]>([])
  useEffect(() => { api.getFirstScanPlan().then(setPlan, () => setPlan([])) }, [])
  const [report, setReport] = useState<ScanReport | null>(null)
  const [scan, setScan] = useState<{ steps: string[]; current: number; waiting?: string } | null>(null)
  const [preview, setPreview] = useState<{ text: string; answer: (send: boolean) => void } | null>(null)
  const [reviewing, setReviewing] = useState<ScanFinding[] | null>(null)
  const [crashes, setCrashes] = useState<CrashGroup[]>([])
  // What the person said was wrong, kept on this PC. Only the desktop app has it.
  const [wrong, setWrong] = useState<FeedbackEntry[]>([])
  const reloadWrong = () => { if (desktop) api.listScanFeedback().then(setWrong, () => setWrong([])) }
  useEffect(() => { if (mode === "results") reloadWrong() }, [mode])
  const [steps, setSteps] = useState<Opinion | null>(null)
  const [support, setSupport] = useState<string | null>(null)
  const [reportOpen, setReportOpen] = useState(false)
  // The first-scan page shows until this PC has started a scan, or the person picks the options first.
  const [guideSkipped, setGuideSkipped] = useState(false)
  const abort = useRef<AbortController | null>(null)
  const lastOptions = useRef<Options | null>(null)

  const changeLevel = (l: AutoFixLevel) => { setLevel(l); api.setScanLevel(l).catch((e) => notifications.show({ color: "red", message: String(e) })) }
  const startScan = async (o: Options) => {
    lastOptions.current = o
    markScanStarted()
    abort.current = new AbortController()
    const names = stepNames(o)
    setScan({ steps: names, current: 0 }); setMode("scanning")
    try {
      setReport(await api.runScan(o, {
        signal: abort.current.signal,
        onStep: (i) => setScan({ steps: names, current: i }),
        confirmSend: (text) => new Promise<boolean>((res) => { setScan({ steps: names, current: names.indexOf("Claude"), waiting: "Claude" }); setPreview({ text, answer: (send) => { setPreview(null); res(send) } }) }),
      }))
      setMode("results")
    } catch (e) {
      if ((e as Error).name !== "AbortError") notifications.show({ color: "red", title: "The scan didn't finish", message: String(e) })
      setMode("options")
    }
  }
  const cancelScan = () => { abort.current?.abort(); preview?.answer(false) }

  if (mode !== "quick") {
    return (
      <Stack gap="xl" maw={1100}>
        {mode === "results" && report ? (
          <>
          <ScanResults
            report={report} level={level ?? "ask"} crashes={crashes}
            onReview={setReviewing}
            onRescan={() => setMode("options")}
            onUndo={async (id) => setReport(await api.undoScanFix(id))}
            onUndoAll={async (ids) => { let r = report; for (const id of ids) r = await api.undoScanFix(id); setReport(r) }}
            onSteps={setSteps}
            onRetryClaude={() => lastOptions.current && startScan({ ...lastOptions.current, ai: true })}
            onOpenSettings={() => go("settings")}
            onResume={async () => setReport(await api.resumeScanFixes())}
            onSaveGood={() => notifications.show({ message: "Saved. Later scans will compare with today." })}
            onShowFullReport={isTauri() ? () => setReportOpen(true) : undefined}
            onReportWrong={desktop ? async (id, reason) => { await api.addScanFeedback(id, reason); reloadWrong() } : undefined}
            onIgnore={isTauri() ? async (id, reason, revisitOn) => {
              await api.ignoreFinding(id, reason, revisitOn)
              const gone = report.findings.find((f) => f.id === id)
              setReport({
                ...report,
                findings: report.findings.filter((f) => f.id !== id),
                ignored: [...(report.ignored ?? []).filter((i) => i.id !== id), { id, title: gone?.title ?? id, reason: reason.split(/\s+/).filter(Boolean).join(" "), ignoredOn: new Date().toISOString().slice(0, 10), revisitOn }],
              })
            } : undefined}
            onUnignore={isTauri() ? async (id) => {
              await api.unignoreFinding(id)
              setReport({ ...report, ignored: (report.ignored ?? []).filter((i) => i.id !== id), reappeared: (report.reappeared ?? []).filter((i) => i.id !== id) })
              notifications.show({ message: "It will show in the findings again after the next scan." })
            } : undefined}
            onShowReport={async () => { try { setSupport(await api.getSupportReport()) } catch (e) { notifications.show({ color: "red", title: "Couldn't build the report", message: String(e) }) } }}
          />
          {desktop && <FeedbackList entries={wrong} onRemove={async (i) => { await api.removeScanFeedback(i); reloadWrong() }} getText={api.scanFeedbackText} />}
          </>
        ) : (
          <>
            <PageHeader title="Health check" context={mode === "scanning" ? (scan && scan.steps[scan.current] === "Safe fixes" ? "Applying safe fixes. Each one is logged." : "Scanning. You can keep using your PC.") : "A full scan looks for what's behind crashes, Wi-Fi drops and wrong settings."} actions={<Button variant="default" onClick={() => (mode === "scanning" ? cancelScan() : setMode("quick"))}>{mode === "scanning" ? "Cancel" : "Back to quick check"}</Button>} />
            {mode === "options" && level !== null && !guideSkipped && !hasStartedScan() && (
              <FirstScanGuide plan={plan} onStart={() => startScan({ symptoms: [], since: "Not sure", note: "", deep: false, ai: false, level })} onOptions={() => setGuideSkipped(true)} />
            )}
            {mode === "options" && keySaved !== null && level !== null && (guideSkipped || hasStartedScan()) && <ScanOptions key={String(keySaved)} level={level} onLevelChange={changeLevel} onStart={startScan} claudeAvailable={keySaved} />}
            {mode === "scanning" && scan && <ScanProgress steps={scan.steps} current={scan.current} waiting={scan.waiting} onCancel={cancelScan} />}
          </>
        )}
        {mode === "results" && report && <WindowsSupportCard />}
        <ClaudePreview opened={!!preview} text={preview?.text ?? ""} onSend={() => preview?.answer(true)} onSkip={() => preview?.answer(false)} />
        <ReportDialog opened={reportOpen} onClose={() => setReportOpen(false)} getText={api.scanReportText} onSave={api.scanReportSave} />
        <StepsDialog opinion={steps} onClose={() => setSteps(null)} />
        <SupportReportDialog
          opened={support !== null}
          text={support ?? ""}
          onClose={() => setSupport(null)}
          onSave={async () => { try { const where = await api.saveSupportReport(support ?? ""); notifications.show({ message: `Saved to ${where}.` }) } catch (e) { notifications.show({ color: "red", title: "Couldn't save the report", message: String(e) }) } }}
          onCopy={async () => { try { await navigator.clipboard.writeText(support ?? ""); notifications.show({ message: "Report copied." }) } catch { notifications.show({ color: "red", message: "Couldn't copy. Select the text and copy it by hand." }) } }}
        />
        <ChangeDialog
          opened={!!reviewing}
          onClose={() => setReviewing(null)}
          title={`Review ${reviewing?.length === 1 ? "1 fix" : `${reviewing?.length ?? 0} fixes`}`}
          description={`These are all the settings that will change. Each one is logged and can be undone.${isTauri() ? " A restore point is made first." : ""}${reviewing?.some((f) => f.restart) ? " Some changes only take effect after you restart Windows." : ""}`}
          restorePointOption={!isTauri()}
          changes={reviewing?.flatMap((f) => f.changes) ?? []}
          confirmLabel={`Apply ${reviewing?.length === 1 ? "1 fix" : `${reviewing?.length ?? 0} fixes`}`}
          onConfirm={async (opts) => { setReport(await api.applyScanFixes((reviewing ?? []).map((f) => f.id), opts)) }}
        />
      </Stack>
    )
  }
  return <QuickCheck onFullScan={api.scanAvailable() ? () => setMode("options") : undefined} />
}

function QuickCheck({ onFullScan }: { onFullScan?: () => void }) {
  const [items, setItems] = useState<HealthFinding[]>([])
  const [checking, setChecking] = useState(true)
  const [fixing, setFixing] = useState<HealthFinding[] | null>(null)
  const [bios, setBios] = useState<HealthFinding | null>(null)
  const [passedOpen, { toggle: togglePassed }] = useDisclosure(false)
  const focus = focusParam()

  const [failed, setFailed] = useState<string | null>(null)
  const run = async () => {
    setChecking(true); setFailed(null)
    try { setItems(await api.getHealth()) } catch (e) { setFailed(String(e)) } finally { setChecking(false) }
  }
  useEffect(() => { run() }, [])

  const open = items.filter((i) => i.severity !== "ok").sort((a, b) => order.indexOf(a.severity) - order.indexOf(b.severity))
  const passed = items.filter((i) => i.severity === "ok")
  const auto = open.filter((i) => i.fixKind === "auto")
  const count = (s: Severity) => items.filter((i) => i.severity === s).length

  const context = checking ? "Checking…" : failed ? "The check didn't finish." : open.length === 0 ? "Nothing to fix." :
    [count("problem") && `${count("problem")} problem`, count("warn") && `${count("warn")} worth fixing`, count("info") && `${count("info")} optional`].filter(Boolean).join(" · ")

  return (
    <Stack gap="xl" maw={1100}>
      <PageHeader
        title="Health check"
        context={context}
        actions={<>
          <Button variant="subtle" onClick={run} loading={checking}>Check again</Button>
          {auto.length > 0 && <Button variant={onFullScan ? "default" : "filled"} onClick={() => setFixing(auto)}>Fix {auto.length} automatically</Button>}
          {onFullScan && <Button onClick={onFullScan}>Full scan</Button>}
        </>}
      />

      {failed && <Alert color="red" title="Windows didn't answer">{failed}</Alert>}

      {open.length > 0 && (
        <Table layout="fixed">
          <Table.Tbody>
            {open.map((f, i) => (
              <Reveal key={f.id} index={i}>{(st) => (
              <Table.Tr style={st} bg={focus === f.id ? "var(--mantine-color-dark-6)" : undefined}>
                <Table.Td>
                  <Group gap="sm" mb={2}>
                    <Text size="sm" fw={500}>{f.check}</Text>
                    <SeverityBadge severity={f.severity} />
                  </Group>
                  <Text size="sm" c="dimmed" maw={640}>{f.detail}</Text>
                </Table.Td>
                <Table.Td ta="right">
                  {f.fixKind === "auto" && <RowAction onClick={() => setFixing([f])}>Fix</RowAction>}
                  {f.fixKind === "bios" && <RowAction onClick={() => setBios(f)}>BIOS steps</RowAction>}
                  {f.fixKind === "manual" && (
                    <Popover width={300} position="bottom-end">
                      <Popover.Target><Button size="xs" variant="default">How to fix</Button></Popover.Target>
                      <Popover.Dropdown><Text size="sm">{f.fix}</Text></Popover.Dropdown>
                    </Popover>
                  )}
                </Table.Td>
              </Table.Tr>
              )}</Reveal>
            ))}
          </Table.Tbody>
        </Table>
      )}

      {passed.length > 0 && (
        <Stack gap="sm">
          <Anchor size="sm" component="button" onClick={togglePassed} w="fit-content">{passedOpen ? "Hide" : "Show"} {passed.length} checks that passed</Anchor>
          <Collapse expanded={passedOpen}>
            <Table layout="fixed" highlightOnHover={false}>
              <Table.Tbody>
                {passed.map((f) => (
                  <Table.Tr key={f.id}>
                    <Table.Td w="30%"><Text size="sm">{f.check}</Text></Table.Td>
                    <Table.Td><Text size="sm" c="dimmed">{f.detail}</Text></Table.Td>
                  </Table.Tr>
                ))}
              </Table.Tbody>
            </Table>
          </Collapse>
        </Stack>
      )}

      <PcFacts />

      <ChangeDialog
        opened={!!fixing}
        onClose={() => setFixing(null)}
        title={fixing?.length === 1 ? `Fix: ${fixing[0].check}` : `Fix ${fixing?.length ?? 0} findings`}
        changes={fixing?.flatMap((f) => f.changes ?? []) ?? []}
        confirmLabel="Apply"
        onConfirm={async (opts) => {
          const list = fixing ?? []
          for (const [i, f] of list.entries()) {
            opts.onProgress(i, list.length, f.check)
            await api.fixFinding(f.id, { ...opts, createRestorePoint: opts.createRestorePoint && i === 0, quiet: list.length > 1 })
          }
          if (list.length > 1) notifications.show({ message: `Fixed ${list.length} findings: ${list.map((f) => f.check.toLowerCase()).join(", ")}` })
          setItems(await api.getHealth())
        }}
      />
      <ChangeDialog
        opened={!!bios}
        onClose={() => setBios(null)}
        title={`${bios?.check ?? ""} is set in the BIOS`}
        description={`${bios?.fix ?? ""} Lathe can restart straight into BIOS setup. Save your work first.`}
        changes={[]}
        restorePointOption={false}
        confirmLabel="Restart into BIOS"
        onConfirm={async () => { await new Promise((r) => setTimeout(r, 400)) }}
      />
    </Stack>
  )
}
