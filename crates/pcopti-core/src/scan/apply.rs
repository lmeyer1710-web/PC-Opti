//! Applying the scan's automatic fixes, safely. NOT used by the app yet: the screen only reports until this has
//! been tried on a real PC.
//!
//! The rules (`rules.rs`) say which fixes qualify: found by a rule, facts read in this scan, not under policy,
//! not while the drive reports errors. This module adds the live conditions of plan section 9 and then makes the
//! change through the same journal as every other change, so each one is logged and can be undone. Anything the
//! PC could not answer counts as "no": a probe that failed blocks the fix.

use crate::journal::{apply_saving, Journal};
use crate::registry::{Hive, RegValue, Registry};
use crate::tweaks;

/// The "Automatic fixes" setting.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Level {
    /// Fix by itself and list what was done.
    Auto,
    /// Fix by itself and tell the person after, with Undo.
    Tell,
    /// Nothing changes until the person reviews it.
    Ask,
    /// The scan only reports; every fix is a button.
    Off,
}

impl Level {
    pub fn name(self) -> &'static str {
        match self {
            Level::Auto => "auto",
            Level::Tell => "tell",
            Level::Ask => "ask",
            Level::Off => "off",
        }
    }
    pub fn parse(s: &str) -> Option<Level> {
        Some(match s {
            "auto" => Level::Auto,
            "tell" => Level::Tell,
            "ask" => Level::Ask,
            "off" => Level::Off,
            _ => return None,
        })
    }
}

/// The saved "Automatic fixes" level, read from the settings file at `path`.
///
/// A file that does not exist means the person never chose, so the default applies: `Auto` (Louis's choice). A file
/// that exists but cannot be read, is not the expected JSON, or holds a level we do not know is damaged: this setting
/// gates changes to the PC, so it falls back to `Ask`, which changes nothing until the person presses Fix.
///
/// `Auto` and `Tell` behave the same in the backend: both apply fixes at the end of a scan (after the first scan on
/// the PC). They differ only on the screen, where `Tell` adds an after-the-fact notice listing each fix with Undo.
pub fn level_from_file(path: &std::path::Path) -> Level {
    let text = match std::fs::read_to_string(path) {
        Ok(t) => t,
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => return Level::Auto,
        Err(_) => return Level::Ask,
    };
    // A file from a newer Lathe may mean something else by "level": the cautious choice stands.
    if crate::schema::refuse_newer(&text, "scan setting").is_err() {
        return Level::Ask;
    }
    serde_json::from_str::<serde_json::Value>(&text)
        .ok()
        .and_then(|v| v.get("level").and_then(|l| l.as_str()).and_then(Level::parse))
        .unwrap_or(Level::Ask)
}

/// Whether this PC has finished a scan before. The first scan on a PC never changes anything by itself, whatever
/// the level: the person sees what would be fixed and presses Fix. Anything unreadable counts as "no".
pub fn scanned_before(record: &std::path::Path) -> bool {
    std::fs::read_to_string(record)
        .ok()
        .filter(|t| crate::schema::refuse_newer(t, "scan record").is_ok())
        .and_then(|t| serde_json::from_str::<serde_json::Value>(&t).ok())
        .is_some_and(|v| v.get("scanned").and_then(|s| s.as_bool()) == Some(true))
}

/// Records that a scan finished. Call it after the scan completed, never before.
pub fn mark_scanned(record: &std::path::Path) -> Result<(), String> {
    crate::data_backup::guard(record)?;
    crate::schema::save(record, &serde_json::json!({ "scanned": true }), "scan record", false)
}

/// May a scan apply fixes by itself, without the person pressing Fix? Only at auto or tell, and not on the
/// first scan on this PC.
pub fn may_apply_by_itself(level: Level, record: &std::path::Path) -> bool {
    matches!(level, Level::Auto | Level::Tell) && scanned_before(record)
}

/// What the PC is doing right now. `None` means it could not be found out, and that blocks like a "yes".
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Environment {
    pub game_running: Option<bool>,
    pub restart_pending: Option<bool>,
    pub updates_installing: Option<bool>,
    pub safe_mode: Option<bool>,
    /// System Protection is on, so a restore point can be made.
    pub restore_point_ready: Option<bool>,
}

const SESSION: &str = r"SYSTEM\CurrentControlSet\Control\Session Manager";
const WU: &str = r"SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update";
const CBS: &str = r"SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing";
const SR: &str = r"SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore";

impl Environment {
    /// The parts that are plain registry reads. The caller adds the process-based ones (`game_running`,
    /// `updates_installing`).
    pub fn from_registry(reg: &dyn Registry) -> Environment {
        let has = |hive, path: &str, name: &str| reg.get(hive, path, name).map(|v| v.is_some());
        // RebootRequired and RebootPending are empty keys: their existence is the signal, not a value.
        let restart_pending = (|| -> Result<bool, String> {
            Ok(has(Hive::Hklm, SESSION, "PendingFileRenameOperations")?
                || reg.key_exists(Hive::Hklm, &format!(r"{WU}\RebootRequired"))?
                || reg.key_exists(Hive::Hklm, &format!(r"{CBS}\RebootPending"))?)
        })();
        // The SafeBoot option key exists only while Windows is running in safe mode.
        let safe_mode = has(Hive::Hklm, r"SYSTEM\CurrentControlSet\Control\SafeBoot\Option", "OptionValue");
        let restore_point_ready = reg.get(Hive::Hklm, SR, "RPSessionInterval").map(|v| v == Some(RegValue::Dword(1)));
        Environment { game_running: None, restart_pending: restart_pending.ok(), updates_installing: None, safe_mode: safe_mode.ok(), restore_point_ready: restore_point_ready.ok() }
    }
}

/// Why Windows says it is waiting for a restart, for the "restart first" notice before a benchmark or a change.
/// Read-only: three registry reads, nothing is written or restarted.
#[derive(Clone, Debug, PartialEq, Eq, serde::Serialize)]
#[serde(rename_all = "camelCase")]
pub struct PendingRestart {
    /// `Some(true)` when any source says so, `Some(false)` when all three could be read and none does, `None` when
    /// none says so and at least one could not be read (unknown is never shown as "no restart needed").
    pub pending: Option<bool>,
    /// Plain sentences, one per source that says a restart is waiting.
    pub reasons: Vec<&'static str>,
    /// What to show: the notice when a restart is waiting, a plain "could not tell" when unknown, nothing otherwise.
    pub notice: Option<&'static str>,
}

/// Reads the three places Windows records a pending restart: Windows Update (`RebootRequired`), servicing
/// (`RebootPending`) and queued file renames (`PendingFileRenameOperations`).
pub fn pending_restart(reg: &dyn Registry) -> PendingRestart {
    let sources: [(&'static str, Result<bool, String>); 3] = [
        ("Windows Update is waiting for a restart.", reg.key_exists(Hive::Hklm, &format!(r"{WU}\RebootRequired"))),
        ("Windows servicing (an update or a feature) is waiting for a restart.", reg.key_exists(Hive::Hklm, &format!(r"{CBS}\RebootPending"))),
        ("A file is queued to be replaced at the next start.", reg.get(Hive::Hklm, SESSION, "PendingFileRenameOperations").map(|v| v.is_some())),
    ];
    let reasons: Vec<&'static str> = sources.iter().filter(|(_, r)| matches!(r, Ok(true))).map(|(t, _)| *t).collect();
    let unreadable = sources.iter().any(|(_, r)| r.is_err());
    let pending = if !reasons.is_empty() { Some(true) } else if unreadable { None } else { Some(false) };
    let notice = match pending {
        Some(true) => Some("Windows is waiting for a restart. Restart first for a fair result."),
        None => Some("Lathe could not tell whether Windows is waiting for a restart."),
        Some(false) => None,
    };
    PendingRestart { pending, reasons, notice }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Decision {
    Apply,
    /// Apply later, when the condition is gone.
    Wait(&'static str),
    /// Do not apply by itself; show it as a question.
    Ask(&'static str),
    /// Leave it alone, and say why.
    Skip(&'static str),
}

/// The registry repair behind a rule's automatic-fix id, or `None` for an id this does not know.
pub fn tweak_for(fix_id: &str) -> Option<&'static str> {
    Some(match fix_id {
        "crash.dump_type" => "fix.crash-dump",
        "svc.start#Dhcp" => "fix.svc-dhcp",
        "svc.start#Dnscache" => "fix.svc-dnscache",
        "svc.start#EventLog" => "fix.svc-eventlog",
        _ => return None,
    })
}

/// The finding (rule id) a fix belongs to, so the screen can show it under that finding.
pub fn finding_for(fix_id: &str) -> Option<&'static str> {
    Some(match fix_id {
        "crash.dump_type" => "crash.no-evidence",
        "svc.start#Dhcp" | "svc.start#Dnscache" | "svc.start#EventLog" => "svc.disabled",
        _ => return None,
    })
}

/// Every fix that belongs to a finding.
pub fn fixes_of(finding: &str) -> Vec<&'static str> {
    ["crash.dump_type", "svc.start#Dhcp", "svc.start#Dnscache", "svc.start#EventLog"].into_iter().filter(|f| finding_for(f) == Some(finding)).collect()
}

/// What a fix changes, in the words the screen shows. Fixed text: nothing from the PC.
pub struct FixText {
    pub kind: &'static str,
    pub target: &'static str,
    pub from: &'static str,
    pub to: &'static str,
}

pub fn fix_text(fix_id: &str) -> Option<FixText> {
    let svc = |target| FixText { kind: "service", target, from: "Disabled", to: "Automatic" };
    Some(match fix_id {
        "svc.start#Dhcp" => svc("DHCP Client (Dhcp) startup"),
        "svc.start#Dnscache" => svc("DNS Client (Dnscache) startup"),
        "svc.start#EventLog" => svc("Windows Event Log (EventLog) startup"),
        "crash.dump_type" => FixText { kind: "setting", target: "Crash dump type", from: "Off", to: "Automatic memory dump" },
        _ => return None,
    })
}

/// The value the rule saw and the fix replaces: Disabled (4) for a service, dumps off (0) for crash dumps.
fn bad_value(fix_id: &str) -> RegValue {
    RegValue::Dword(if fix_id == "crash.dump_type" { 0 } else { 4 })
}

/// `fix_id` must be one the rules gate (`rules::evaluate`, `automatic_fixes`) let through; this adds only the
/// live conditions and does not repeat the gate.
pub fn decide(fix_id: &str, env: &Environment, journal: &Journal, reg: &dyn Registry) -> Decision {
    let Some(tweak) = tweak_for(fix_id) else { return Decision::Skip("PC-Opti has no automatic fix for this.") };
    // The setting may have changed since the scan: only the exact bad value the rule saw is replaced.
    let def = tweaks::find(tweak).expect("repair tweaks exist");
    for op in &def.ops {
        match reg.get(op.hive, op.path, op.name) {
            Ok(Some(v)) if v == bad_value(fix_id) => {}
            Ok(Some(v)) if Some(&v) == Some(&op.desired(Some(&v))) => return Decision::Skip("Already fixed."),
            Ok(_) => return Decision::Skip("This setting changed since the scan, so PC-Opti leaves it alone."),
            Err(_) => return Decision::Skip("PC-Opti could not read this setting."),
        }
    }
    // Condition 5 and 7: what the person undid is left alone; what came back after a fix is a question.
    let past: Vec<_> = journal.entries.iter().filter(|e| e.tweak_id == tweak && !e.pending).collect();
    if past.iter().any(|e| e.reverted) {
        return Decision::Skip("You undid this earlier, so PC-Opti leaves it alone.");
    }
    if !past.is_empty() {
        return Decision::Ask("PC-Opti fixed this before and it came back. Something else may keep changing it, so pressing Fix again changes nothing: it only asks you the same question.");
    }
    // Condition 6 and 8: the PC must be calm and known to be.
    match env.restore_point_ready {
        Some(true) => {}
        _ => return Decision::Skip("System Protection is off or unknown, so no restore point can be made."),
    }
    for (value, why) in [
        (env.game_running, "A game is running."),
        (env.restart_pending, "Windows is waiting for a restart."),
        (env.updates_installing, "Windows is installing updates."),
        (env.safe_mode, "Windows is in safe mode."),
    ] {
        if value != Some(false) {
            return Decision::Wait(if value.is_none() { "PC-Opti could not tell whether it is a good moment." } else { why });
        }
    }
    Decision::Apply
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Outcome {
    /// Changed, logged and read back. `restart` says a restart may be needed for it to take effect.
    Applied { restart: bool },
    Waiting(&'static str),
    Asked(&'static str),
    Skipped(&'static str),
    Failed(String),
}

/// The state the screen shows for a finding, from the outcomes of its fixes: fixed if any was applied, else
/// waiting, else still open (left alone, came back after an earlier fix, failed: the notes say which). The
/// screen's "put back" state is not used here: it means a change that was made and then restored.
/// `automatic` says whether Lathe did it by itself or the person pressed the button.
pub fn finding_state(outcomes: &[&Outcome], automatic: bool) -> &'static str {
    let any = |p: fn(&Outcome) -> bool| outcomes.iter().any(|o| p(o));
    if any(|o| matches!(o, Outcome::Applied { .. })) {
        if automatic { "fixed-auto" } else { "fixed" }
    } else if any(|o| matches!(o, Outcome::Waiting(_))) {
        "waiting"
    } else {
        "open"
    }
}

/// Decides each fix, makes one restore point if any will apply, then applies and reads each back. `save` is
/// called before every write, as in `apply_saving`. If the restore point cannot be made, nothing changes.
/// `fixes` must only hold ids that passed the rules gate (`scan::rules` `automatic_fixes`); duplicates are
/// applied once.
pub fn run(
    fixes: &[String],
    env: &Environment,
    reg: &mut dyn Registry,
    journal: &mut Journal,
    now: &str,
    save: &mut dyn FnMut(&Journal) -> Result<(), String>,
    restore_point: &mut dyn FnMut(usize) -> Result<(), String>,
) -> Vec<(String, Outcome)> {
    let mut unique: Vec<&String> = Vec::new();
    for f in fixes {
        if !unique.contains(&f) {
            unique.push(f);
        }
    }
    let decisions: Vec<(String, Decision)> = unique.into_iter().map(|f| (f.clone(), decide(f, env, journal, reg))).collect();
    let mut out: Vec<(String, Outcome)> = Vec::new();
    let to_apply = decisions.iter().filter(|(_, d)| *d == Decision::Apply).count();
    // The number is for the restore point's name ("before N changes").
    let rp_failed = to_apply > 0 && restore_point(to_apply).is_err();
    for (id, d) in decisions {
        out.push((id.clone(), match d {
            Decision::Wait(w) => Outcome::Waiting(w),
            Decision::Ask(a) => Outcome::Asked(a),
            Decision::Skip(s) => Outcome::Skipped(s),
            Decision::Apply if rp_failed => Outcome::Asked("A restore point could not be made, so nothing was changed."),
            Decision::Apply => apply_one(&id, reg, journal, now, save),
        }));
    }
    out
}

fn apply_one(fix_id: &str, reg: &mut dyn Registry, journal: &mut Journal, now: &str, save: &mut dyn FnMut(&Journal) -> Result<(), String>) -> Outcome {
    let tweak = tweak_for(fix_id).expect("decide only says Apply for known fixes");
    if let Err(e) = apply_saving(reg, journal, &[tweak.to_string()], now, save) {
        return Outcome::Failed(e);
    }
    // Read it back: a write that was accepted but did not stick is a failure, not a success.
    let def = tweaks::find(tweak).expect("repair tweaks exist");
    for op in def.ops {
        match reg.get(op.hive, op.path, op.name) {
            Ok(v) if v.as_ref() == Some(&op.desired(v.as_ref())) => {}
            Ok(_) => return Outcome::Failed(format!("{} did not change.", op.target())),
            Err(e) => return Outcome::Failed(e),
        }
    }
    Outcome::Applied { restart: true }
}

#[cfg(test)]
mod tests {
    #[test]
    fn files_from_a_newer_lathe_fall_back_to_ask_and_are_not_overwritten() {
        let d = std::env::temp_dir().join(format!("lathe-newer-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&d);
        std::fs::create_dir_all(&d).unwrap();
        let (level, record) = (d.join("scan-settings.json"), d.join("scan-record.json"));
        std::fs::write(&level, r#"{"schemaVersion":99,"level":"auto"}"#).unwrap();
        std::fs::write(&record, r#"{"schemaVersion":99,"scanned":true}"#).unwrap();
        assert_eq!(level_from_file(&level), Level::Ask);
        assert!(!scanned_before(&record));
        assert!(mark_scanned(&record).is_err());
        assert!(std::fs::read_to_string(&record).unwrap().contains("99"));
        // An older, unstamped file still reads, and the next save stamps it.
        std::fs::write(&level, r#"{"level":"tell"}"#).unwrap();
        std::fs::write(&record, r#"{"scanned":true}"#).unwrap();
        assert_eq!(level_from_file(&level), Level::Tell);
        assert!(scanned_before(&record));
        mark_scanned(&record).unwrap();
        assert!(std::fs::read_to_string(&record).unwrap().contains("schemaVersion"));
        let _ = std::fs::remove_dir_all(&d);
    }

    use super::*;
    use crate::journal::revert_tweak;
    use crate::registry::MemoryRegistry;

    fn calm() -> Environment {
        Environment { game_running: Some(false), restart_pending: Some(false), updates_installing: Some(false), safe_mode: Some(false), restore_point_ready: Some(true) }
    }
    fn svc(r: &mut MemoryRegistry, name: &str, start: u32) {
        r.set(Hive::Hklm, &format!(r"SYSTEM\CurrentControlSet\Services\{name}"), "Start", &RegValue::Dword(start)).unwrap();
    }
    fn start(r: &MemoryRegistry, name: &str) -> Option<RegValue> {
        r.get(Hive::Hklm, &format!(r"SYSTEM\CurrentControlSet\Services\{name}"), "Start").unwrap()
    }
    fn go(fixes: &[&str], env: &Environment, r: &mut MemoryRegistry, j: &mut Journal, rp: &mut dyn FnMut(usize) -> Result<(), String>) -> Vec<(String, Outcome)> {
        let ids: Vec<String> = fixes.iter().map(|s| s.to_string()).collect();
        run(&ids, env, r, j, "now", &mut |_| Ok(()), rp)
    }

    #[test]
    fn a_calm_pc_gets_the_fix_logged_after_one_restore_point() {
        let (mut r, mut j, mut points) = (MemoryRegistry::default(), Journal::default(), 0);
        svc(&mut r, "Dhcp", 4);
        r.set(Hive::Hklm, r"SYSTEM\CurrentControlSet\Control\CrashControl", "CrashDumpEnabled", &RegValue::Dword(0)).unwrap();
        let out = go(&["svc.start#Dhcp", "crash.dump_type"], &calm(), &mut r, &mut j, &mut |_| { points += 1; Ok(()) });
        assert!(out.iter().all(|(_, o)| *o == Outcome::Applied { restart: true }), "{out:?}");
        assert_eq!(points, 1, "one restore point for the whole run");
        assert_eq!(start(&r, "Dhcp"), Some(RegValue::Dword(2)));
        assert_eq!(j.entries.len(), 2);
    }

    #[test]
    fn every_fix_can_be_undone_through_the_journal() {
        let (mut r, mut j) = (MemoryRegistry::default(), Journal::default());
        svc(&mut r, "Dnscache", 4);
        go(&["svc.start#Dnscache"], &calm(), &mut r, &mut j, &mut |_| Ok(()));
        revert_tweak(&mut r, &mut j, "fix.svc-dnscache").unwrap();
        assert_eq!(start(&r, "Dnscache"), Some(RegValue::Dword(4)));
    }

    #[test]
    fn anything_unknown_or_busy_blocks_and_nothing_changes() {
        let cases: [fn(&mut Environment); 6] = [
            |e| e.game_running = Some(true),
            |e| e.restart_pending = Some(true),
            |e| e.updates_installing = Some(true),
            |e| e.safe_mode = Some(true),
            |e| e.game_running = None,
            |e| e.safe_mode = None,
        ];
        for tweak in cases {
            let (mut r, mut j, mut points) = (MemoryRegistry::default(), Journal::default(), 0);
            svc(&mut r, "Dhcp", 4);
            let mut env = calm();
            tweak(&mut env);
            let out = go(&["svc.start#Dhcp"], &env, &mut r, &mut j, &mut |_| { points += 1; Ok(()) });
            assert!(matches!(out[0].1, Outcome::Waiting(_)), "{out:?}");
            assert_eq!((points, start(&r, "Dhcp")), (0, Some(RegValue::Dword(4))));
            assert!(j.entries.is_empty());
        }
    }

    #[test]
    fn no_system_protection_means_no_automatic_fix() {
        for rp in [Some(false), None] {
            let (mut r, mut j) = (MemoryRegistry::default(), Journal::default());
            svc(&mut r, "Dhcp", 4);
            let env = Environment { restore_point_ready: rp, ..calm() };
            let out = go(&["svc.start#Dhcp"], &env, &mut r, &mut j, &mut |_| Ok(()));
            assert!(matches!(out[0].1, Outcome::Skipped(_)));
            assert_eq!(start(&r, "Dhcp"), Some(RegValue::Dword(4)));
        }
    }

    #[test]
    fn a_failed_restore_point_changes_nothing() {
        let (mut r, mut j) = (MemoryRegistry::default(), Journal::default());
        svc(&mut r, "Dhcp", 4);
        let out = go(&["svc.start#Dhcp"], &calm(), &mut r, &mut j, &mut |_| Err("no".into()));
        assert!(matches!(out[0].1, Outcome::Asked(_)));
        assert_eq!(start(&r, "Dhcp"), Some(RegValue::Dword(4)));
        assert!(j.entries.is_empty());
    }

    #[test]
    fn what_the_person_undid_is_left_alone_and_what_came_back_is_a_question() {
        let (mut r, mut j) = (MemoryRegistry::default(), Journal::default());
        svc(&mut r, "Dhcp", 4);
        go(&["svc.start#Dhcp"], &calm(), &mut r, &mut j, &mut |_| Ok(()));
        // Something sets it back to Disabled: PC-Opti stops and asks.
        svc(&mut r, "Dhcp", 4);
        let out = go(&["svc.start#Dhcp"], &calm(), &mut r, &mut j, &mut |_| Ok(()));
        assert!(matches!(out[0].1, Outcome::Asked(_)), "{out:?}");
        // The person undoes the fix: from then on it is left alone.
        svc(&mut r, "Dhcp", 2);
        revert_tweak(&mut r, &mut j, "fix.svc-dhcp").unwrap();
        svc(&mut r, "Dhcp", 4);
        let out = go(&["svc.start#Dhcp"], &calm(), &mut r, &mut j, &mut |_| Ok(()));
        assert!(matches!(out[0].1, Outcome::Skipped(_)), "{out:?}");
    }

    #[test]
    fn unknown_fix_ids_are_skipped() {
        let (mut r, mut j) = (MemoryRegistry::default(), Journal::default());
        let out = go(&["svc.start#WlanSvc", "gpu.tdr-override"], &calm(), &mut r, &mut j, &mut |_| Ok(()));
        assert!(out.iter().all(|(_, o)| matches!(o, Outcome::Skipped(_))));
    }

    #[test]
    fn a_failed_save_stops_the_write() {
        let (mut r, mut j) = (MemoryRegistry::default(), Journal::default());
        svc(&mut r, "Dhcp", 4);
        let ids = vec!["svc.start#Dhcp".to_string()];
        let out = run(&ids, &calm(), &mut r, &mut j, "now", &mut |_| Err("disk full".into()), &mut |_| Ok(()));
        assert!(matches!(out[0].1, Outcome::Failed(_)));
        assert_eq!(start(&r, "Dhcp"), Some(RegValue::Dword(4)));
    }

    #[test]
    fn environment_reads_the_registry_and_treats_errors_as_unknown() {
        let mut r = MemoryRegistry::default();
        r.set(Hive::Hklm, SR, "RPSessionInterval", &RegValue::Dword(1)).unwrap();
        let e = Environment::from_registry(&r);
        assert_eq!((e.restore_point_ready, e.restart_pending, e.safe_mode), (Some(true), Some(false), Some(false)));
        assert_eq!((e.game_running, e.updates_installing), (None, None), "the caller adds the process-based ones");
        r.set(Hive::Hklm, r"SYSTEM\CurrentControlSet\Control\SafeBoot\Option", "OptionValue", &RegValue::Dword(1)).unwrap();
        assert_eq!(Environment::from_registry(&r).safe_mode, Some(true));
    }

    #[test]
    fn a_value_that_is_no_longer_the_bad_one_is_not_overwritten() {
        let (mut r, mut j) = (MemoryRegistry::default(), Journal::default());
        svc(&mut r, "Dhcp", 3);
        let out = go(&["svc.start#Dhcp"], &calm(), &mut r, &mut j, &mut |_| Ok(()));
        assert!(matches!(out[0].1, Outcome::Skipped(_)), "{out:?}");
        assert_eq!(start(&r, "Dhcp"), Some(RegValue::Dword(3)));
        // Dumps: only "off" (0) is replaced, not a setting the person chose.
        r.set(Hive::Hklm, r"SYSTEM\CurrentControlSet\Control\CrashControl", "CrashDumpEnabled", &RegValue::Dword(3)).unwrap();
        let out = go(&["crash.dump_type"], &calm(), &mut r, &mut j, &mut |_| Ok(()));
        assert!(matches!(out[0].1, Outcome::Skipped(_)), "{out:?}");
        assert!(j.entries.is_empty());
    }

    #[test]
    fn a_fix_already_in_place_or_a_missing_value_is_skipped_with_no_journal_entry() {
        let (mut r, mut j) = (MemoryRegistry::default(), Journal::default());
        svc(&mut r, "Dhcp", 2);
        let out = go(&["svc.start#Dhcp", "svc.start#Dnscache"], &calm(), &mut r, &mut j, &mut |_| Ok(()));
        assert!(out.iter().all(|(_, o)| matches!(o, Outcome::Skipped(_))), "{out:?}");
        assert!(j.entries.is_empty());
    }

    #[test]
    fn the_same_fix_twice_in_one_run_is_applied_once() {
        let (mut r, mut j) = (MemoryRegistry::default(), Journal::default());
        svc(&mut r, "Dhcp", 4);
        let out = go(&["svc.start#Dhcp", "svc.start#Dhcp"], &calm(), &mut r, &mut j, &mut |_| Ok(()));
        assert_eq!((out.len(), j.entries.len()), (1, 1));
    }

    #[test]
    fn an_empty_key_counts_as_restart_pending() {
        // On Windows RebootRequired and RebootPending are keys with no values.
        for key in [format!(r"{WU}\RebootRequired"), format!(r"{CBS}\RebootPending")] {
            let mut r = MemoryRegistry::default();
            r.empty_keys.push((Hive::Hklm, key));
            assert_eq!(Environment::from_registry(&r).restart_pending, Some(true));
        }
        let mut r = MemoryRegistry::default();
        r.set(Hive::Hklm, SESSION, "PendingFileRenameOperations", &RegValue::Str("x".into())).unwrap();
        assert_eq!(Environment::from_registry(&r).restart_pending, Some(true));
    }

    #[test]
    fn a_registry_that_cannot_tell_makes_restart_pending_unknown() {
        struct Blind;
        impl Registry for Blind {
            fn get(&self, _: Hive, _: &str, _: &str) -> Result<Option<RegValue>, String> { Ok(None) }
            fn set(&mut self, _: Hive, _: &str, _: &str, _: &RegValue) -> Result<(), String> { Ok(()) }
            fn delete(&mut self, _: Hive, _: &str, _: &str) -> Result<(), String> { Ok(()) }
        }
        assert_eq!(Environment::from_registry(&Blind).restart_pending, None);
    }

    #[test]
    fn the_pending_restart_notice_names_each_source_and_never_calls_unknown_fine() {
        let none = pending_restart(&MemoryRegistry::default());
        assert_eq!((none.pending, none.notice, none.reasons.len()), (Some(false), None, 0));
        let mut r = MemoryRegistry::default();
        r.empty_keys.push((Hive::Hklm, format!(r"{WU}\RebootRequired")));
        r.set(Hive::Hklm, SESSION, "PendingFileRenameOperations", &RegValue::Str("x".into())).unwrap();
        let some = pending_restart(&r);
        assert_eq!(some.pending, Some(true));
        assert_eq!(some.reasons, vec!["Windows Update is waiting for a restart.", "A file is queued to be replaced at the next start."]);
        assert!(some.notice.unwrap().contains("Restart first for a fair result"));
        // A registry that cannot be read says so; it never shows "no restart needed".
        struct Broken;
        impl Registry for Broken {
            fn get(&self, _: Hive, _: &str, _: &str) -> Result<Option<RegValue>, String> { Err("denied".into()) }
            fn set(&mut self, _: Hive, _: &str, _: &str, _: &RegValue) -> Result<(), String> { Ok(()) }
            fn delete(&mut self, _: Hive, _: &str, _: &str) -> Result<(), String> { Ok(()) }
        }
        let unknown = pending_restart(&Broken);
        assert_eq!(unknown.pending, None);
        assert!(unknown.notice.unwrap().contains("could not tell"));
    }

    #[test]
    fn a_finding_shows_fixed_waiting_or_open() {
        let applied = Outcome::Applied { restart: true };
        let (wait, asked, skipped, failed) = (Outcome::Waiting("w"), Outcome::Asked("a"), Outcome::Skipped("s"), Outcome::Failed("f".into()));
        assert_eq!(finding_state(&[&applied, &wait], true), "fixed-auto");
        assert_eq!(finding_state(&[&applied], false), "fixed");
        assert_eq!(finding_state(&[&wait, &skipped], true), "waiting");
        assert_eq!(finding_state(&[&asked, &skipped], true), "open", "a fix that came back is a question, not a success");
        assert_eq!(finding_state(&[&skipped], true), "open");
        assert_eq!(finding_state(&[&failed], true), "open");
    }

    #[test]
    fn every_fix_has_a_finding_a_text_and_a_tweak_and_findings_list_their_fixes() {
        for fix in ["crash.dump_type", "svc.start#Dhcp", "svc.start#Dnscache", "svc.start#EventLog"] {
            assert!(finding_for(fix).is_some() && fix_text(fix).is_some() && tweak_for(fix).is_some(), "{fix}");
            assert!(fixes_of(finding_for(fix).unwrap()).contains(&fix));
        }
        assert_eq!(fixes_of("svc.disabled").len(), 3);
        assert!(fixes_of("wifi.new-driver").is_empty());
    }

    fn record(name: &str) -> std::path::PathBuf {
        let d = std::env::temp_dir().join(format!("lathe-first-scan-{}-{name}", std::process::id()));
        let _ = std::fs::remove_dir_all(&d);
        d.join("scan-record.json")
    }

    #[test]
    fn the_first_scan_never_applies_by_itself_even_at_auto() {
        let r = record("first");
        for level in [Level::Auto, Level::Tell, Level::Ask, Level::Off] {
            assert!(!may_apply_by_itself(level, &r), "{level:?}");
        }
    }

    #[test]
    fn after_a_finished_scan_auto_and_tell_apply_but_ask_and_off_do_not() {
        let r = record("second");
        mark_scanned(&r).unwrap();
        assert!(may_apply_by_itself(Level::Auto, &r) && may_apply_by_itself(Level::Tell, &r));
        assert!(!may_apply_by_itself(Level::Ask, &r) && !may_apply_by_itself(Level::Off, &r));
    }

    #[test]
    fn a_damaged_or_wrong_record_counts_as_the_first_scan() {
        let r = record("damaged");
        std::fs::create_dir_all(r.parent().unwrap()).unwrap();
        for bad in ["", "not json", "{}", r#"{"scanned":false}"#, r#"{"scanned":"yes"}"#, "[true]"] {
            std::fs::write(&r, bad).unwrap();
            assert!(!scanned_before(&r), "{bad:?}");
            assert!(!may_apply_by_itself(Level::Auto, &r));
        }
    }

    #[test]
    fn the_level_names_round_trip_and_unknown_ones_are_refused() {
        for l in [Level::Auto, Level::Tell, Level::Ask, Level::Off] {
            assert_eq!(Level::parse(l.name()), Some(l));
        }
        assert_eq!(Level::parse("yes"), None);
    }

    #[test]
    fn the_restore_point_is_told_how_many_changes_are_coming() {
        let (mut r, mut j) = (MemoryRegistry::default(), Journal::default());
        svc(&mut r, "Dhcp", 4);
        svc(&mut r, "Dnscache", 4);
        let mut told = vec![];
        run(&["svc.start#Dhcp".to_string(), "svc.start#Dnscache".to_string(), "svc.start#EventLog".to_string()], &calm(), &mut r, &mut j, "now", &mut |_| Ok(()), &mut |n| { told.push(n); Ok(()) });
        assert_eq!(told, [2], "EventLog has no bad value to fix, so two changes");
    }

    #[test]
    fn a_missing_settings_file_is_auto_but_a_damaged_or_unknown_one_is_ask() {
        let r = record("level");
        let path = r.with_file_name("scan-settings.json");
        assert_eq!(level_from_file(&path), Level::Auto, "never chosen: the default");
        std::fs::create_dir_all(path.parent().unwrap()).unwrap();
        for good in [Level::Auto, Level::Tell, Level::Ask, Level::Off] {
            std::fs::write(&path, format!(r#"{{"level":"{}"}}"#, good.name())).unwrap();
            assert_eq!(level_from_file(&path), good);
        }
        for bad in ["", "not json", "{}", r#"{"level":"yes"}"#, r#"{"level":3}"#, "[]", r#"{"level":"AUTO"}"#] {
            std::fs::write(&path, bad).unwrap();
            assert_eq!(level_from_file(&path), Level::Ask, "{bad:?}");
        }
        // Unreadable for another reason than "not found": a directory where the file should be.
        std::fs::remove_file(&path).unwrap();
        std::fs::create_dir(&path).unwrap();
        assert_eq!(level_from_file(&path), Level::Ask);
    }
}
