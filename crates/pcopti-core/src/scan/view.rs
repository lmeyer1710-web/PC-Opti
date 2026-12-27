//! The scan as the Health screen shows it: the same JSON shape as `ScanReport` in `src/lib/scan.ts`.
//!
//! Everything here is fixed text written by us. Nothing from the PC (a program, device or network name) is put
//! into a title, line or reason; evidence lines carry fact names and counts only.

use super::apply;
use super::ai_input::{fmt_time, AiInput, Catalog, CatalogItem};
use super::diagnosis::{Checked, Confidence};
use super::fact::{FactFile, FactState, Facts, Time};
use super::rules::Report;
use serde::Serialize;

#[derive(Clone, Debug, Serialize)]
pub struct Change {
    pub kind: &'static str,
    pub target: String,
    pub from: String,
    pub to: String,
}

#[derive(Clone, Debug, Serialize)]
pub struct FindingView {
    pub id: String,
    pub area: &'static str,
    pub severity: &'static str,
    pub title: &'static str,
    pub line: &'static str,
    pub why: &'static str,
    pub evidence: Vec<String>,
    pub handling: &'static str,
    pub state: &'static str,
    pub changes: Vec<Change>,
    pub restart: bool,
    /// "Show your work": exactly what this finding rests on.
    pub work: WorkView,
}

/// What a finding rests on, in plain words: the rule, its threshold, and each fact with its value and where it came from.
#[derive(Clone, Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct WorkView {
    /// Stable rule id, such as `wifi.driver-drops`.
    pub rule: String,
    /// The rule's trigger in plain words (the same line the card shows).
    pub trigger: &'static str,
    /// How well the rule is supported: "documented", "measured" or "anecdote" (see `evidence.rs`). Empty if not recorded.
    pub evidence_tier: &'static str,
    pub facts: Vec<WorkFact>,
}

#[derive(Clone, Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct WorkFact {
    /// Fact id as the collector wrote it; `id@N` is record N of an event fact, newest first.
    pub id: String,
    pub label: String,
    /// The value, in the same plain words as the evidence line.
    pub shows: String,
    /// When that one event happened (UTC), for `id@N` facts.
    pub happened: Option<String>,
    /// Where the collector says it read this from, cleaned and shortened. Empty if it did not say.
    pub source: String,
    /// When the collector read it.
    pub read_at: Option<String>,
}

fn clean_source(s: &str) -> String {
    let t: String = s.chars().filter(|c| !c.is_control()).take(80).collect();
    t.trim().to_string()
}

fn work(f: &Facts, rule: &'static str, trigger: &'static str, evidence: &[String]) -> WorkView {
    let mut facts: Vec<WorkFact> = Vec::new();
    for e in evidence {
        let (base, rec) = match e.split_once('@') {
            Some((b, n)) => (b, n.parse::<usize>().ok()),
            None => (e.as_str(), None),
        };
        let fact = f.get(base);
        let happened = rec.and_then(|n| f.record(base, n, 3650)).map(|r| fmt_time(r.at));
        let item = WorkFact {
            id: e.clone(),
            label: label(e),
            shows: evidence_line(f, e),
            happened,
            source: fact.map(|x| clean_source(&x.source)).unwrap_or_default(),
            read_at: fact.and_then(|x| x.read_at.as_deref()).map(clean_source),
        };
        if !facts.iter().any(|x| x.id == item.id) {
            facts.push(item);
        }
    }
    WorkView { rule: rule.to_string(), trigger, evidence_tier: super::evidence::tier_of(rule).unwrap_or(""), facts }
}

#[derive(Clone, Debug, Serialize)]
pub struct StepsView {
    pub title: String,
    pub text: String,
    pub items: Vec<String>,
}

#[derive(Clone, Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct OpinionView {
    pub id: String,
    pub confidence: &'static str,
    pub title: String,
    pub line: String,
    pub why: String,
    pub evidence: Vec<String>,
    pub doesnt_fit: Vec<String>,
    pub would_change: Vec<String>,
    pub steps: StepsView,
}

#[derive(Clone, Debug, Serialize)]
pub struct NoteView {
    pub what: String,
    pub reason: &'static str,
}

#[derive(Clone, Debug, Serialize)]
pub struct ChangeView {
    pub when: String,
    pub what: String,
}

#[derive(Clone, Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ScanReportView {
    pub scanned_at: String,
    pub findings: Vec<FindingView>,
    pub opinions: Vec<OpinionView>,
    pub claude: &'static str,
    pub unchecked: Vec<NoteView>,
    pub changes: Vec<ChangeView>,
    /// Facts a rule looked at, that were read, and that no finding cites.
    pub passed: usize,
    /// The scan was stopped before it finished. What is listed was read; the rest was not measured. No fix is offered.
    pub partial: bool,
    /// Facts that were read but no rule looked at. Collected, not judged: never counted as passed.
    pub not_evaluated: usize,
    pub wifi_drops: Option<usize>,
    pub blue_screens: Option<usize>,
    pub outcomes: Vec<()>,
    pub sent_text: String,
    pub game_running: bool,
}

/// Title, line, why, area, severity for each rule.
pub(super) fn rule_text(rule: &str) -> (&'static str, &'static str, &'static str, &'static str, &'static str) {
    match rule {
        "crash.bugcheck" => ("Stability", "problem", "Windows showed a blue screen", "Windows stopped itself in the last 30 days.", "The stop codes narrow it down but do not name one cause. The same crash can show in more than one log; it is counted once."),
        "crash.power-loss" => ("Stability", "problem", "The PC restarted with no crash record", "Twice or more, with no blue screen and no power-button press.", "That points at power or hardware (the power supply or cable, heat, a failing part), not at a Windows setting. These records cannot tell a power cut from a freeze that reset the PC."),
        "crash.freeze" => ("Stability", "problem", "The PC froze and was turned off by hand", "Twice or more, ended with the power button.", "A freeze with no crash record can come from a driver, the graphics card, memory or heat. This scan cannot tell which."),
        "crash.no-evidence" => ("Stability", "warn", "Crash recording is off or not working", "The next crash would leave no evidence.", "Windows can save a small file when it crashes, which is the best clue to the cause. This setting did not cause a crash, but leaving it off would hide the next one."),
        "hw.whea-fatal" => ("Stability", "problem", "Windows logged a fatal hardware error", "In the last 30 days.", "These are reported by the processor, memory or a device itself. One is a reason to check the hardware, not a proven fault."),
        "hw.whea-corrected" => ("Stability", "warn", "Corrected hardware errors keep coming", "Three or more in a week, after startup.", "Windows fixed each one, so nothing was lost. This counts the events Windows logs as \"A corrected hardware error has occurred\" (Event IDs 17, 19 and 47: PCIe, processor and memory). Microsoft's documentation does not list those IDs, so the source is that event text. A steady stream is worth a look at heat and overclock settings; it does not say which part, if any, is at fault."),
        "gpu.hang" => ("Stability", "warn", "The graphics driver stopped responding", "Three or more times in a week.", "Windows restarted the driver each time. Causes include the driver, heat, an overclock or a failing card."),
        "gpu.tdr-override" => ("Settings", "warn", "A graphics timeout override is set", "Microsoft says not to change this outside driver work.", "This value changes how long Windows waits before restarting a stuck graphics driver. Tweak guides often suggest it, so it may be deliberate. It does not prove it caused a problem."),
        "gpu.throttle" => ("Stability", "warn", "The graphics card was slowing itself down", "It reported a heat or power-fault slowdown during the scan.", "This is a snapshot of one moment, not a history. A card running hot under load does this to protect itself; check the fans, dust and case airflow. A power cap on its own is normal and is not flagged. Scan again while a game is running for a better look."),
        "wifi.driver-drops" => ("Network", "warn", "Wi-Fi drops reported by the adapter driver", "Most disconnects came with a driver reason.", "A driver reason is a clue, not proof: a lost signal can be reported the same way. Here the adapter also reset itself or the drops rose after a driver change."),
        "wifi.after-sleep" => ("Network", "warn", "Wi-Fi drops right after the PC wakes", "Most disconnects came within two minutes of waking.", "The adapter may be slow to come back after sleep. That fits the power settings or the driver."),
        "wifi.power-saving" => ("Network", "warn", "Wi-Fi power saving is on", "Drops follow waking from sleep.", "Windows may switch the adapter off to save power. Change one Wi-Fi thing at a time so you can tell which helped."),
        "wifi.new-driver" => ("Network", "warn", "Wi-Fi drops began after a driver change", "At least twice as often since the newest adapter driver.", "The quiet period before the change is known from the log. Timing is a clue, not proof."),
        "net.upstream-down" => ("Network", "warn", "The router or the internet stopped answering", "A probe to the router or the internet did not answer.", "That points past the PC: the router, the modem or the provider. Restarting them, or testing another device on the same Wi-Fi, tells you which. Changing PC settings is unlikely to help."),
        "svc.disabled" => ("Settings", "warn", "A Windows service is turned off", "It is set to Disabled, which is not a Windows default.", "Some services are turned off on purpose. This does not prove it caused any symptom."),
        "boot.nondefault" => ("Settings", "warn", "Test signing is on", "A boot option Windows does not use by default.", "It lets unsigned drivers load. It is a setting, not a proven cause of any problem, and changing it needs a restart."),
        "driver.verifier-on" => ("Settings", "warn", "Driver Verifier is checking drivers", "It is meant for driver testing.", "It can slow the PC and cause crashes on purpose, to catch faulty drivers."),
        "game.anticheat" => ("Settings", "warn", "Some games' anti-cheat may not start", "Secure Boot is off, or this PC has no TPM 2.0.", "A few recent online games check for both before they run. If you do not play them, this does not matter. Changing it means a BIOS setting, so PC-Opti only explains it and never changes it."),
        "disk.errors" => ("Stability", "problem", "The drive reported retries", "Three or more in a week.", "A drive that retries is struggling. Back up what matters before anything else."),
        "gpu.driver-old" => ("Settings", "info", "The graphics driver is a year or more old", "Its build date is at least a year before this scan.", "Windows records the build date of the installed graphics driver, and this one is a year or more old. That is only a date: it does not mean anything is wrong, that a newer driver exists for your card, or that a newer one would change how games run. The maker's own support page for your card lists what it currently offers. Nothing here installs or changes a driver."),
        "ram.speed-below-rated" => ("Settings", "info", "Memory runs below the speed its modules report", "The memory runs slower than the speed the modules report; a BIOS memory profile may be off.", "This is information, not a fault. The speed the modules report can be just the standard one, so it may not be what your kit is sold for. Check the memory or motherboard maker's guide before changing anything in the BIOS. Lathe makes no promise about speed from this."),
        "saves.documents-onedrive" => ("Settings", "info", "Your Documents folder is kept in OneDrive", "Windows reports the Documents folder inside OneDrive.", "Many games keep their saves under Documents. When that folder syncs with OneDrive, a save can be held back while it uploads, or OneDrive can keep a second copy if two PCs disagree. This is where the folder is, not a sign that any save is at risk, and this check has not been run on a real PC yet. Lathe's save backup copies saves to a folder you choose and does not change OneDrive."),
        "memory.low-virtual" => ("Stability", "info", "Windows logged a low virtual memory condition", "At least once in the last 30 days.", "Microsoft documents this event as Windows diagnosing that the PC ran short of virtual memory (RAM plus the page file). One now and then is common when many large programs are open. This scan does not say which program used the memory or whether the page file is the cause. The page-file setting is listed as a place to look, and Windows can manage its size itself."),
        "memory.low-virtual-repeated" => ("Stability", "warn", "Windows keeps running short of virtual memory", "Three or more times in the last 30 days.", "Microsoft documents this event as Windows diagnosing that the PC ran short of virtual memory (RAM plus the page file). Seen repeatedly, it is worth checking how much RAM is in use during your usual games and programs, and the page-file setting. This scan does not say which program used the memory or promise any change in speed."),
        "defender.game-exclusions" => ("Settings", "info", "Windows Security skips some game folders", "One or more game library folders are on its exclusion list.", "Windows Security (Defender) is set not to scan these folders. People often add them to stop a game stuttering or a mod being removed. A folder that is not scanned is not looked at, so a harmful file put there would not be caught by it. This only says the exclusions exist; it does not say they are wrong, and Lathe does not add or remove any."),
        "battery.worn" => ("Settings", "warn", "The battery holds less charge than when new", "It holds under 70% of the charge it was designed for.", "Batteries lose capacity as they age; this is normal wear, not a fault, and it only means shorter time away from the charger. A replacement is the only fix. Lathe cannot change it."),
        "cpu.firmware-limited" => ("Settings", "info", "Windows logged that the firmware limited the processor", "Three or more times in the last 7 days.", "Microsoft documents this as a warning that the processor cannot run at full speed because system firmware limits it. It is often seen on laptops on battery or in heat, and on PCs with power or temperature limits set in the BIOS. This scan does not say why it happened or how much it matters. Your PC or motherboard maker's support page for your model is the place to ask."),
        "disk.health" => ("Stability", "problem", "A drive reports a problem", "Its health status, error count, wear or longest request time is unusually high.", "This is what the drive says about itself, through the summary Windows keeps (not full SMART, and some drives leave fields blank). A quiet drive can still fail without warning, so keep backups either way. Back up what matters before anything else."),
        "disk.system-low" => ("Settings", "warn", "The Windows drive is low on free space", "Less than 11 GB free.", "Microsoft says feature updates typically need 6 GB to 11 GB or more of free space, and monthly (quality) updates 2 GB to 3 GB or more. Updates may fail or wait until there is room. Freeing space is the step; Windows Settings, System, Storage shows what is using it."),
        "update.repeated-failure" => ("Settings", "info", "A Windows update keeps failing to install", "Three or more failed installs in the last 14 days.", "Windows logged that it failed to install an update, repeatedly. This counts attempts, so one update that is retried each day counts each time. It does not say why. Free space and a pending restart are two things Lathe can show; Windows Settings, Windows Update, shows which update it is and whether it is still waiting."),
        "boot.slower" => ("Stability", "warn", "Windows has become slower to start", "The last three starts took at least half as long again as the ones before.", "Windows timed each start. This says it got slower, not why: new startup programs, a driver or Windows update, or a nearly full drive are common causes. Compare with what changed around then."),
        "display.refresh-below-max" => ("Display", "info", "Your screen is set below its highest refresh rate", "Windows lists a higher refresh rate for this screen at the same size.", "Lathe only reads this; it does not change your display. Windows may simply have picked a lower rate, or the screen may be running at 60 Hz because of the cable or the driver. To check: open Settings > System > Display > Advanced display and choose the highest refresh rate there. If the higher rate is not offered or the screen goes blank, check the cable (older HDMI cables and ports may not have the bandwidth for high refresh rates; DisplayPort or a newer HDMI cable usually does), confirm that the display itself supports the rate, and try a clean driver install from the graphics maker. A monitor whose identification data (EDID) was stripped by an adapter or a switch can also be stuck at 60 Hz. This says nothing about how many frames a game will run at."),
        "self.tweak-suspect" => ("Stability", "warn", "The first failure came after a PC-Opti change", "Within 72 hours.", "This is a flag to look, not a verdict. The timing could be chance; undoing the change is a way to find out."),
        _ => ("Settings", "warn", "A rule found something", "", ""),
    }
}

fn label(id: &str) -> String {
    let base = id.split('@').next().unwrap_or(id);
    let name = match base {
        "crash.unclean_restart" => "Unexpected restarts (Kernel-Power 41)",
        "crash.bugcheck" => "Blue screen records (WER 1001)",
        "crash.config.dump_type" => "Crash dump setting",
        "crash.dump_setup_failed" => "Crash dump setup failures",
        "wifi.disconnected" => "Wi-Fi disconnects (WLAN-AutoConfig 8003)",
        "wifi.adapter_reset" => "Wi-Fi adapter resets",
        "wifi.driver_installed" => "Wi-Fi driver install",
        "power.resume" => "Wake from sleep",
        "gpu.timeout" => "Graphics driver timeouts (Display 4101)",
        "gpu.config.tdr_delay" => "TdrDelay",
        "gpu.config.tdr_level" => "TdrLevel",
        "battery.design_capacity" => "Battery design capacity (mWh)",
        "battery.full_capacity" => "Battery full charge now (mWh)",
        "mem.low_virtual" => "Low virtual memory (Resource-Exhaustion-Detector 2004)",
        "disk.event#153" => "Drive retries (disk 153)",
        "cpu.firmware_limited" => "Processor limited by firmware (Kernel-Processor-Power 37)",
        "update.install_failed" => "Windows update install failures (WindowsUpdateClient 20)",
        "journal.change" => "PC-Opti changes",
        "disk.system_free_gb" => "Free space on the Windows drive, GB",
        "boot.time" => "Startup times (Diagnostics-Performance 100)",
        "boot.option#testsigning" => "Test signing",
        "driver.verifier.drivers" => "Driver Verifier",
        "sys.secure_boot" => "Secure Boot",
        "sys.tpm.present" => "TPM present",
        "sys.tpm.version" => "TPM version",
        "hw.whea#17" => "Corrected hardware errors (WHEA 17)",
        "hw.whea#19" => "Corrected hardware errors (WHEA 19)",
        "hw.whea#47" => "Corrected hardware errors (WHEA 47)",
        "hw.whea#18" => "Fatal hardware errors (WHEA 18)",
        "hw.whea#20" => "Fatal hardware errors (WHEA 20)",
        "hw.whea#46" => "Fatal hardware errors (WHEA 46)",
        "ram.configured_mts" => "Memory running at, MT/s",
        "ram.rated_mts" => "Speed the modules report, MT/s",
        _ if base.starts_with("display.refresh_millihz#") => return format!("Screen refresh rate ({})", &base[24..]),
        _ if base.starts_with("display.max_refresh_millihz#") => return format!("Screen's highest listed refresh rate ({})", &base[28..]),
        _ if base.starts_with("disk.health#") => return format!("Drive health ({})", &base[12..]),
        _ if base.starts_with("disk.media_errors#") => return format!("Drive uncorrected errors ({})", &base[18..]),
        _ if base.starts_with("disk.latency_max_ms#") => return format!("Drive longest request, ms ({})", &base[20..]),
        _ if base.starts_with("disk.wear#") => return format!("Drive wear used, % ({})", &base[10..]),
        _ => return base.strip_prefix("svc.start#").map_or_else(|| base.to_string(), |s| format!("{s} service start type")),
    };
    name.to_string()
}

/// "Wi-Fi disconnects (WLAN-AutoConfig 8003): 14 in the last 30 days" or "TdrDelay: 10".
fn evidence_line(f: &Facts, id: &str) -> String {
    let base = id.split('@').next().unwrap_or(id);
    let name = label(id);
    // Refresh rates are stored in thousandths of a hertz; a person reads whole hertz.
    if base.starts_with("display.refresh_millihz#") || base.starts_with("display.max_refresh_millihz#") {
        if let Some(n) = f.number(base) {
            return format!("{name}: {} Hz", (n + 500) / 1000);
        }
    }
    match f.value(base) {
        Some(v) if v.get("records").is_some() => {
            let n = v.get("count").and_then(|c| c.as_u64()).or_else(|| v.get("records").and_then(|r| r.as_array()).map(|r| r.len() as u64)).unwrap_or(0);
            if id.contains('@') { format!("{name}: one of {n}") } else { format!("{name}: {n} in the last 30 days") }
        }
        Some(v) => match (v.as_str(), v.as_i64(), v.as_bool()) {
            (Some(s), ..) if s.len() <= 40 => format!("{name}: {s}"),
            (_, Some(n), _) => format!("{name}: {n}"),
            (_, _, Some(b)) => format!("{name}: {}", if b { "on" } else { "off" }),
            _ => name,
        },
        None => name,
    }
}

fn why_not_read(f: &Facts, id: &str) -> &'static str {
    match f.get(id).map(|x| (x.state, x.note.as_deref())) {
        None => match f.collector_problem(id) {
            Some("timeout") => "Windows took too long to answer, so this was not measured.",
            Some("cancelled") => "You stopped the scan before this check ran, so this was not measured.",
            Some("skipped") => "The scan reached its time limit before this check started, so this was not measured.",
            Some("error") => "This check stopped with an error, so this was not measured.",
            _ => "This check did not finish, so nothing is known about it.",
        },
        Some((FactState::Denied, _)) => "Windows denied access: it needs administrator rights. Open Lathe as administrator and scan again.",
        Some((FactState::Timeout, _)) => "Windows took too long to answer.",
        Some((FactState::Unsupported, Some("channel_disabled"))) => "That Windows log is turned off, so there is no history.",
        Some((FactState::Unsupported, _)) => "This Windows doesn't offer it.",
        Some((FactState::Error, _)) => "Windows returned an error.",
        Some(_) => "Not read.",
    }
}

/// The plain title of a finding, for lists outside the report (such as "Lathe leaves these alone").
pub fn finding_title(rule: &str) -> &'static str {
    rule_text(rule).2
}

/// Checks the collector does not make yet. Listed, never shown as passed.
const NOT_COLLECTED_YET: [&str; 2] = ["journal.change", "boot.option#testsigning"];

fn count_in(f: &Facts, id: &str, days: i64) -> Option<usize> {
    f.is_read(id).then(|| f.records(id, days).len())
}

pub fn view(file: &FactFile, report: &Report, input: Option<&AiInput>, now: Time, sent_text: String) -> ScanReportView {
    let f = Facts::new(file, now);
    let findings: Vec<FindingView> = report
        .findings
        .iter()
        .map(|x| {
            let (area, severity, title, line, why) = rule_text(x.rule);
            let mut evidence: Vec<String> = Vec::new();
            for e in &x.evidence {
                let l = evidence_line(&f, e);
                if !evidence.contains(&l) {
                    evidence.push(l);
                }
            }
            // A finding with a fix that passed the rules gate is eligible: the app decides whether to apply it
            // by itself, ask first or leave it to a button, from the person's setting.
            let fixes: Vec<_> = report.automatic_fixes.iter().filter(|_| !file.scan.partial).filter(|fx| apply::finding_for(fx) == Some(x.rule)).filter_map(|fx| apply::fix_text(fx)).collect();
            let changes: Vec<Change> = fixes.iter().map(|t| Change { kind: t.kind, target: t.target.to_string(), from: t.from.to_string(), to: t.to.to_string() }).collect();
            let handling = if changes.is_empty() { "none" } else { "auto" };
            FindingView { id: x.rule.to_string(), area, severity, title, line, why, evidence, handling, state: "open", restart: !changes.is_empty(), changes, work: work(&f, x.rule, line, &x.evidence) }
        })
        .collect();
    let cited: std::collections::HashSet<&str> = report.findings.iter().flat_map(|x| x.evidence.iter().map(|e| e.split('@').next().unwrap_or(e))).collect();
    let evaluated: std::collections::HashSet<&str> = report.evaluated.iter().map(|s| s.as_str()).collect();
    let passed = file.facts.iter().filter(|x| x.state.is_read() && evaluated.contains(x.id.as_str()) && !cited.contains(x.id.as_str())).count();
    let not_evaluated = file.facts.iter().filter(|x| x.state.is_read() && !evaluated.contains(x.id.as_str()) && !cited.contains(x.id.as_str())).count();
    let unchecked = report
        .not_checked
        .iter()
        .map(|id| NoteView { what: label(id), reason: if NOT_COLLECTED_YET.contains(&id.as_str()) { "This preview doesn't read this yet." } else { why_not_read(&f, id) } })
        .collect();
    let blue = match (count_in(&f, "crash.bugcheck", 30), count_in(&f, "crash.unclean_restart", 30)) {
        (None, None) => None,
        (a, b) => {
            let k41 = f.records("crash.unclean_restart", 30).iter().filter(|r| r.data.get("BugcheckCode").is_some_and(|c| c != "0")).count();
            let _ = b;
            Some(a.unwrap_or(0).max(k41))
        }
    };
    let changes = input
        .map(|i| i.timeline.iter().filter(|t| t.kind == "change").map(|t| ChangeView { when: t.time.replace('T', " ").replace('Z', " UTC"), what: t.what.to_string() }).collect())
        .unwrap_or_default();
    ScanReportView {
        scanned_at: "just now".into(),
        findings,
        opinions: vec![],
        claude: "off",
        unchecked,
        changes,
        passed,
        partial: file.scan.partial,
        not_evaluated,
        wifi_drops: count_in(&f, "wifi.disconnected", 7),
        blue_screens: blue,
        outcomes: vec![],
        sent_text,
        game_running: false,
    }
}

/// Turns the checked answer into the "Claude's view" cards. Evidence ids become the same plain lines as findings.
pub fn opinions(checked: &Checked, file: &FactFile, now: Time, catalog: &[CatalogItemFull]) -> Vec<OpinionView> {
    let f = Facts::new(file, now);
    checked
        .diagnosis
        .problems
        .iter()
        .enumerate()
        .map(|(i, p)| {
            let step = p.manual_step_ids.first().and_then(|id| catalog.iter().find(|c| &c.id == id));
            let first_sentence = p.explanation.split_inclusive('.').next().unwrap_or(&p.explanation).trim().to_string();
            OpinionView {
                id: format!("o{}", i + 1),
                confidence: if p.confidence == Confidence::Likely { "likely" } else { "possible" },
                title: p.title.clone(),
                line: first_sentence,
                why: if p.confidence == Confidence::NotEnoughEvidence { format!("There is not enough evidence to name a cause. {}", p.explanation) } else { p.explanation.clone() },
                evidence: p.evidence_ids.iter().map(|e| evidence_line(&f, e)).collect(),
                doesnt_fit: p.against_ids.iter().map(|e| evidence_line(&f, e)).collect(),
                would_change: vec![p.confirm_by.clone()],
                steps: step.map_or_else(
                    || StepsView { title: "No steps for this yet".into(), text: "PC-Opti has no guided steps for this. Scan again after the next problem.".into(), items: vec![] },
                    |s| StepsView { title: s.title.clone(), text: s.text.clone(), items: s.items.clone() },
                ),
            }
        })
        .collect()
}

/// A manual step as the screen shows it. The AI only ever sees `id` and one line (`CatalogItem`).
#[derive(Clone, Debug)]
pub struct CatalogItemFull {
    pub id: String,
    pub title: String,
    pub text: String,
    pub items: Vec<String>,
    pub line: String,
}

/// The guided steps PC-Opti can point at. Wording is ours; the model only picks the id.
pub fn manual_steps() -> Vec<CatalogItemFull> {
    let s = |id: &str, title: &str, line: &str, text: &str, items: &[&str]| CatalogItemFull {
        id: id.into(), title: title.into(), line: line.into(), text: text.into(), items: items.iter().map(|x| x.to_string()).collect(),
    };
    vec![
        s("step.wifi-driver-rollback", "Roll back the Wi-Fi driver", "Roll back the Wi-Fi adapter's driver to the one before the change",
          "This puts back the driver you had before. Wi-Fi cuts out for a moment.",
          &["Right-click Start and open Device Manager.", "Open Network adapters, then double-click your Wi-Fi adapter.", "On the Driver tab, choose Roll Back Driver. If it is greyed out, download the older driver from the maker of your PC or motherboard.", "Restart, then scan again."]),
        s("step.memory-test", "Test your memory", "Test the memory, at standard speed",
          "Games may run a little slower during the test.",
          &["Restart into the BIOS and find the memory page.", "Turn off the speed profile. It is called EXPO, XMP or DOCP.", "Save, exit and use the PC as normal.", "If the crashes stop, try the profile again at a lower speed."]),
        s("step.check-power", "Check the power", "Check the power supply, cable and heat",
          "A restart with no crash record often means the PC lost power.",
          &["Check that the power cable and the plug at the back of the PC are firmly in.", "Try a different wall socket, without a cheap extension lead.", "Check that the fans spin and the vents are clear of dust.", "If it keeps happening, test with another power supply."]),
        s("step.test-other-devices", "See whether other devices drop too", "Check whether other devices lose Wi-Fi at the same moments",
          "If a phone drops at the same time, the router is more likely than this PC.",
          &["Keep a phone or laptop on the same Wi-Fi next to this PC.", "Note the time whenever this PC drops.", "Check whether the other device dropped then too."]),
        s("step.backup-drive", "Back up your files", "Back up important files, then check the drive",
          "A drive that retries can fail without warning.",
          &["Copy what matters to another drive or the cloud now.", "Open Command Prompt as administrator and run: chkdsk C: /scan", "Look at the drive's health in the maker's tool."]),
    ]
}

pub fn catalog(steps: &[CatalogItemFull]) -> Catalog {
    Catalog {
        offered_fixes: vec![],
        manual_steps: steps.iter().map(|s| CatalogItem { id: s.id.clone(), what: s.line.clone(), level: None }).collect(),
    }
}
