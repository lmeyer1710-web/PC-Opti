// Types and sample data for the full scan. The fact types follow fact-format.md (version 1);
// the report types are what the Health check screen shows. Everything below the types is invented.
import type { Change, Severity } from "@/lib/api"

// ---------------------------------------------------------------- facts (fact-format.md)

export type FactState = "ok" | "not_set" | "denied" | "unsupported" | "timeout" | "error"
export type Privacy = "send" | "replace" | "local_only"

export interface EventRecord { at: string; eventId: number; data: Record<string, string> }
export interface EventGroup { count: number; truncated: boolean; first: string | null; last: string | null; records: EventRecord[] }

export interface Fact {
  /** The part before "#" is the kind; the part after names the instance. */
  id: string
  value: string | number | boolean | string[] | EventGroup | null
  state: FactState
  source: string
  observedAt: string | null
  privacy: Privacy
  /** A short fixed code such as "channel_disabled", never free text from Windows. */
  note: string | null
}

export interface ScanFile {
  format: "pcopti.facts"
  version: 1
  synthetic: boolean
  scan: { startedAt: string; finishedAt: string; windowDays: number; utcOffsetMinutes: number; elevated: boolean; collectorVersion: string }
  collectors: { id: string; state: "ok" | "timeout" | "error"; ms: number; note: string | null }[]
  facts: Fact[]
  /** Real names behind network-N and adapter-N. For the screen on this PC only: never sent, never shared. */
  aliases: Record<string, string>
}

/** "Not checked" states: the screen must never show these as passed. */
export const notChecked = (s: FactState) => s === "denied" || s === "unsupported" || s === "timeout" || s === "error"

// ---------------------------------------------------------------- report (what the screen shows)

export type AutoFixLevel = "auto" | "tell" | "ask" | "off"
export type ClaudeStatus = "ok" | "off" | "nokey" | "failed"
export type ScanArea = "Network" | "Stability" | "Settings"
/** auto: may apply by itself. ask: needs a review. steps: guided, Lathe changes nothing. none: nothing to apply. */
export type FixHandling = "auto" | "ask" | "steps" | "none"
export type FixState = "open" | "fixed" | "fixed-auto" | "put-back" | "waiting"

/** One fact behind a finding. */
export interface WorkFact {
  id: string
  label: string
  shows: string
  /** When that one event happened (UTC). Only for single events. */
  happened: string | null
  /** Where the collector says it read it from. May be empty. */
  source: string
  readAt: string | null
}

/** "Show your work": what a finding rests on. Only the desktop app has it; mock findings do not. */
export interface FindingWork {
  rule: string
  trigger: string
  /** How well the rule is supported: documented, measured or anecdote. Empty when not recorded. */
  evidenceTier?: string
  facts: WorkFact[]
}

export interface ScanFinding {
  id: string
  area: ScanArea
  severity: Exclude<Severity, "ok">
  title: string
  line: string
  why: string
  evidence: string[]
  handling: FixHandling
  state: FixState
  changes: Change[]
  restart: boolean
  work?: FindingWork
}

export interface Opinion {
  id: string
  confidence: "likely" | "possible"
  title: string
  line: string
  why: string
  evidence: string[]
  doesntFit: string[]
  wouldChange: string[]
  steps: { title: string; text: string; items: string[] }
}

export interface ScanNote { what: string; reason: string }
export interface ScanChange { when: string; what: string }

export type Verdict = "fixed" | "nochange" | "early"
/** "Did it work?": the same check before and after a fix. */
export interface ScanOutcome { id: string; title: string; line: string; verdict: Verdict; why: string; undoable: boolean }

export interface ScanReport {
  scannedAt: string
  findings: ScanFinding[]
  opinions: Opinion[]
  claude: ClaudeStatus
  /** Checks that could not be read, each with a plain reason. Never counted as passed. */
  unchecked: ScanNote[]
  changes: ScanChange[]
  /** Checks a rule really looked at and found fine. */
  passed: number
  /** The scan was stopped part-way. Show it as partial; no fix is offered from it. */
  partial: boolean
  /** Facts that were read but no rule judged. Never counted in `passed`. */
  notEvaluated: number
  wifiDrops: number | null
  blueScreens: number | null
  outcomes: ScanOutcome[]
  /** The exact text that goes to Claude, with aliases in place of real names. */
  sentText: string
  /** True while a game is running, so automatic fixes wait. */
  gameRunning: boolean
  /** Plain sentences about fixes that were left alone, came back or failed. Desktop app only. */
  fixNotes?: string[]
  /** Findings the person chose to ignore, each with the reason: listed, never hidden. Desktop app only. */
  ignored?: IgnoredFinding[]
  /** Ignored findings that are back, with the plain reason they came back. */
  reappeared?: ReappearedFinding[]
}

export interface IgnoredFinding { id: string; title: string; reason: string; ignoredOn: string; revisitOn: string | null }
export interface ReappearedFinding { id: string; ignoredOn: string; why: string }

export interface ScanOptions {
  symptoms: string[]
  since: string
  note: string
  deep: boolean
  ai: boolean
  level: AutoFixLevel
}

export const SYMPTOMS: { value: string; label: string }[] = [
  { value: "wifi", label: "Wi-Fi drops" },
  { value: "crash", label: "Crashes or restarts" },
  { value: "freeze", label: "Freezes" },
  { value: "slow", label: "Slow" },
  { value: "all", label: "Just check everything" },
]

export const LEVEL_HINT: Record<AutoFixLevel, string> = {
  auto: "Fixes apply at the end of a scan, never the first on a PC, and are listed under Fixed automatically.",
  tell: "Fixes apply, never on the first scan, then a message lists each one with Undo.",
  ask: "Nothing changes until you review it. Fixes that could apply by themselves get a checkbox.",
  off: "The scan only reports. Every fix is a button you press.",
}

const LEVEL_KEY = "pcopti.autoFix"
const isLevel = (v: unknown): v is AutoFixLevel => v === "auto" || v === "tell" || v === "ask" || v === "off"
/** Kept in the browser's storage so no setting has to change in the Rust backend yet. */
export function getAutoFixLevel(): AutoFixLevel {
  try { const v = window.localStorage.getItem(LEVEL_KEY); return isLevel(v) ? v : "auto" } catch { return "auto" }
}
export function setAutoFixLevel(l: AutoFixLevel) {
  try { window.localStorage.setItem(LEVEL_KEY, l) } catch { /* storage unavailable: the choice lasts until the screen closes */ }
}

export const stepNames = (o: Pick<ScanOptions, "deep" | "ai" | "level">): string[] => [
  "Settings, drivers and devices",
  "Wi-Fi history",
  "Crashes and restarts",
  ...(o.deep ? ["Windows files and drives"] : []),
  "Rules and what changed",
  ...(o.ai ? ["Claude"] : []),
  ...(o.level === "auto" || o.level === "tell" ? ["Safe fixes"] : []),
]

// ---------------------------------------------------------------- invented sample data

export type Scenario = "default" | "healthy" | "unread" | "waiting" | "putback" | "followup" | "nokey" | "failed"

const SENT_TEXT = `You said: Wi-Fi drops, crashes or restarts
Windows 11 build 26200, desktop
Wi-Fi: Example AX200, driver 9.2.0, dated 2026-12-09
Network: network-1, router-1

E1  wifi.disconnects      14 in 7 days, 12 reported by driver
E2  wifi.first_drop       2026-12-09, 5 hours after driver change
E3  wifi.signal_before    strong in 13 of 14
E4  crash.bugchecks       3 in 30 days: 0x1A, 0x1A, 0x50
E5  memory.speed          6000, rated 4800 without a profile
E6  gpu.TdrDelay          10, Windows default is 2
Not read: wifi.signal_now (location access is off)

Fixes offered: wifi_rollback_steps, memory_test_steps`

const ch = (kind: Change["kind"], target: string, from: string, to: string): Change => ({ kind, target, from, to })

const FINDINGS: ScanFinding[] = [
  { id: "dump", area: "Stability", severity: "warn", handling: "auto", state: "open", restart: true,
    title: "Crash recording was turned off", line: "The next crash would have left no evidence.",
    why: "Windows can save a small file when it crashes, which is the best clue to the cause. This setting did not cause any crash, but leaving it off would hide the next one.",
    evidence: ["CrashDumpEnabled was 0, which means off. The Windows default is 7, automatic.", "The newest crash file is from 19 December"],
    changes: [ch("registry", "CrashControl\\CrashDumpEnabled", "0", "7")] },
  { id: "dns", area: "Network", severity: "warn", handling: "auto", state: "open", restart: false,
    title: "The DNS Client service was turned off", line: "Without it, website lookups can fail or slow down.",
    why: "Windows uses this service to turn website names into addresses. It was set to Disabled, which is not a Windows default. This does not prove it caused your Wi-Fi drops.",
    evidence: ["Startup type was Disabled. The Windows default is Automatic."],
    changes: [ch("service", "DNS Client (Dnscache) startup", "Disabled", "Automatic")] },
  { id: "drops", area: "Network", severity: "problem", handling: "none", state: "open", restart: false,
    title: "14 Wi-Fi drops in 7 days", line: "12 were reported by the driver.",
    why: "Windows logs a reason for each disconnect. A driver reason is a clue, not proof: a lost signal can be reported the same way.",
    evidence: ["12 with a driver reason, 2 with other reasons (WLAN-AutoConfig 8003)", "All on network-1", "None in the 21 days before 9 December"], changes: [] },
  { id: "power", area: "Network", severity: "warn", handling: "ask", state: "open", restart: false,
    title: "Wi-Fi power saving is on", line: "Held back. Try the driver first, so you know which fix worked.",
    why: "Windows may switch the adapter off to save power. 3 of your drops came while the PC was idle, so this may play a part. Changing two Wi-Fi things at once would hide which one helped.",
    evidence: ["The adapter is allowed to power down", "3 of 14 drops came while the PC was idle"],
    changes: [ch("setting", "Wi-Fi adapter power saving", "On", "Off")] },
  { id: "bsod", area: "Stability", severity: "problem", handling: "none", state: "open", restart: false,
    title: "3 blue screens in 30 days", line: "Stop codes 0x1A, 0x1A and 0x50.",
    why: "Windows stopped itself three times. The codes narrow it down but do not name one cause.",
    evidence: ["Logged at the next start on 2, 11 and 19 December. Each crash came some time before that.", "Kernel-Power 41, stop codes 0x1A, 0x50 and 0x1A"], changes: [] },
  { id: "tdr", area: "Stability", severity: "warn", handling: "ask", state: "open", restart: true,
    title: "A graphics timeout override is set", line: "Microsoft says not to change TdrDelay outside driver work.",
    why: "This value changes how long Windows waits before restarting a stuck graphics driver. Tweak guides often suggest it. It may be deliberate, so Lathe asks first.",
    evidence: ["TdrDelay is 10. The Windows default is 2, used when the value is missing."],
    changes: [ch("registry", "GraphicsDrivers\\TdrDelay", "10", "(not set)")] },
  { id: "hz", area: "Settings", severity: "problem", handling: "ask", state: "open", restart: false,
    title: "Display runs at 60 Hz, not 165 Hz", line: "Your monitor supports 165 Hz at this resolution.",
    why: "Games and scrolling will look smoother at the higher rate. You get 15 seconds to confirm the picture, or it switches back.",
    evidence: ["Display 1 is set to 60 Hz and reports support for 165 Hz"],
    changes: [ch("setting", "Display 1 refresh rate", "60 Hz", "165 Hz")] },
  { id: "proxy", area: "Settings", severity: "warn", handling: "ask", state: "open", restart: false,
    title: "Windows sends web traffic through a proxy", line: "Leave it if you or your work set this up.",
    why: "A proxy can be deliberate, so Lathe asks first. If you do not recognise it, turn it off and run a malware scan.",
    evidence: ["A manual proxy server is on. The Windows default is off."],
    changes: [ch("registry", "Internet Settings\\ProxyEnable", "1", "0")] },
]

const OPINIONS: Opinion[] = [
  { id: "o-wifi", confidence: "likely", title: "Wi-Fi drops: probably the adapter's driver", line: "They began 5 hours after the driver changed.",
    why: "The drops began on 9 December, 5 hours after the Wi-Fi driver changed, and the signal was strong before almost every one. There were none in the 21 days before that.",
    evidence: ["14 drops in 7 days, 12 reported by the driver (WLAN-AutoConfig 8003)", "First drop 5 hours after the driver changed on 9 December", "Strong signal before 13 of the 14 drops"],
    doesntFit: ["3 drops came while the PC was idle, which could also be power saving", "A lost signal can be reported the same way as a driver fault"],
    wouldChange: ["Your phone dropping at the same moments. That would point to the router."],
    steps: { title: "Roll back the Wi-Fi driver", text: "This puts back the driver you had before 9 December. Wi-Fi cuts out for a moment.",
      items: ["Right-click Start and open Device Manager.", "Open Network adapters, then double-click your Wi-Fi adapter.", "On the Driver tab, choose Roll Back Driver. If it is greyed out, download the older driver from the maker of your PC or motherboard.", "Restart, then scan again."] } },
  { id: "o-crash", confidence: "possible", title: "Crashes: possibly unstable memory", line: "All 3 stop codes can come from memory errors.",
    why: "Your memory runs above its standard speed and the stop codes are ones that memory errors can cause. A faulty driver could look the same, so this needs a test before you change anything for good.",
    evidence: ["3 blue screens in 30 days: 0x1A twice, 0x50 once (Kernel-Power 41)", "Memory runs at 6000 MT/s, 4800 without its speed profile"],
    doesntFit: ["No hardware errors were logged in the same period"],
    wouldChange: ["Another crash with the memory speed profile turned off"],
    steps: { title: "Test your memory at standard speed", text: "Games may run a little slower during the test.",
      items: ["Restart into the BIOS and find the memory page.", "Turn off the speed profile. It is called EXPO, XMP or DOCP.", "Save, exit and use the PC as normal.", "If the crashes stop, try the profile again at a lower speed."] } },
]

const CHANGES: ScanChange[] = [
  { when: "9 December, 14:10", what: "Wi-Fi driver changed from 9.1.4 to 9.2.0. First drop 5 hours later." },
  { when: "8 December, 21:32", what: "A Windows update was installed." },
  { when: "1 December, 18:05", what: "Lathe changed the power plan. First blue screen the next day." },
]

/** An invented scan. Real scans will come from the Rust collector through the same shape. */
export function sampleReport(o: ScanOptions, scenario: Scenario = "default"): ScanReport {
  const healthy = scenario === "healthy"
  const unread = scenario === "unread"
  const follow = scenario === "followup"
  const findings = healthy ? [] : FINDINGS.filter((f) => (follow ? ["proxy", "tdr", "bsod"].includes(f.id) : !(unread && f.id === "bsod"))).map((f) => ({ ...f, changes: f.changes.map((c) => ({ ...c })), evidence: [...f.evidence] }))
  const unchecked: ScanNote[] = healthy ? [] : [
    { what: "Wi-Fi signal", reason: "Location access is off. Windows needs it to share Wi-Fi details." },
    ...(unread ? [
      { what: "Crash log", reason: "Windows denied access. Run Lathe as administrator and scan again." },
      { what: "Drive health", reason: "The drive took too long to answer." },
      { what: "Older Wi-Fi history", reason: "The log only goes back 12 days, so earlier drops would not show." },
    ] : []),
  ]
  return {
    scannedAt: follow ? "5 January, 14:20" : "just now",
    findings,
    opinions: healthy ? [] : OPINIONS.filter((p) => (follow ? p.id === "o-crash" : !(unread && p.id === "o-crash"))),
    claude: o.ai ? "ok" : "off",
    unchecked,
    changes: healthy ? [] : CHANGES,
    passed: healthy ? 49 : unread ? 37 : follow ? 45 : 41,
    partial: false,
    notEvaluated: healthy ? 31 : unread ? 24 : follow ? 29 : 27,
    wifiDrops: healthy || follow ? 0 : 14,
    blueScreens: unread ? null : healthy ? 0 : follow ? 1 : 3,
    outcomes: follow ? [
      { id: "c1", title: "Wi-Fi power saving turned off, 22 December", line: "14 drops in the 7 days before, 13 in the 7 days after.", verdict: "nochange", undoable: true, why: "The drops carried on at the same rate, so power saving was not the cause. Undoing it is safe." },
      { id: "c2", title: "Wi-Fi driver rolled back, 29 December", line: "13 drops in the 7 days before, none in the 7 days after.", verdict: "fixed", undoable: false, why: "The PC dropped about twice a day before, so 7 quiet days is a clear result." },
      { id: "c3", title: "Memory speed profile turned off, 29 December", line: "No crashes in 7 days, but they came about 10 days apart before.", verdict: "early", undoable: false, why: "A quiet week could be luck. Lathe checks again on 28 January, after 30 days." },
    ] : [],
    sentText: SENT_TEXT,
    gameRunning: scenario === "waiting",
  }
}
