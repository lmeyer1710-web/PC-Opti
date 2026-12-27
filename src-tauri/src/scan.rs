//! The full scan: run the read-only collector, apply the rules, and optionally ask Claude to explain.
//!
//! This release only reports. Nothing here changes a setting. The facts of the last scan stay in memory (never
//! on disk) so the Claude step can use them after the person has seen what would be sent.

use pcopti_ai::{analyse, Analysis, AnthropicTransport, Model};
use pcopti_core::journal::Journal;
use pcopti_core::scan::apply::{self as fixes, Level, Outcome};
use std::collections::HashMap;
use pcopti_core::scan::{self, AiInput, FactFile, Report, ScanReportView};
use serde::{Deserialize, Serialize};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Mutex;

struct Session {
    file: FactFile,
    report: Report,
    input: Option<AiInput>,
    now: scan::Time,
}

static SESSION: Mutex<Option<Session>> = Mutex::new(None);
static RUNNING: AtomicBool = AtomicBool::new(false);

/// Only these words may be turned into text for Claude; the screen offers exactly this list.
const SYMPTOMS: [(&str, &str); 5] = [("wifi", "Wi-Fi drops"), ("crash", "crashes or restarts"), ("freeze", "freezes"), ("slow", "slow"), ("all", "just check everything")];

#[derive(Deserialize)]
pub struct Options {
    #[serde(default)]
    symptoms: Vec<String>,
    #[serde(default)]
    note: String,
    #[serde(default)]
    ai: bool,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Collect {
    report: ScanReportView,
    sent_text: Option<String>,
    claude_status: &'static str,
    /// Findings the person chose to ignore, with their reasons: listed, never hidden silently.
    ignored: Vec<scan::IgnoredView>,
    /// Ignored findings that are back (worse, or the date came), so the screen can say why.
    reappeared: Vec<scan::ReappearedView>,
    /// Messages about fixes that were tried at the end of the scan (failed, left alone, came back), for a notice.
    fix_notes: Vec<String>,
}

#[derive(Serialize)]
pub struct ClaudeAnswer {
    opinions: Vec<scan::OpinionView>,
    claude: &'static str,
    note: Option<String>,
}

fn now_secs() -> scan::Time {
    std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map(|d| d.as_secs() as scan::Time).unwrap_or(0)
}

/// What the person said, in words we chose, followed by their own note.
fn description(o: &Options) -> String {
    let said: Vec<&str> = o.symptoms.iter().filter_map(|s| SYMPTOMS.iter().find(|(k, _)| k == s).map(|(_, l)| *l)).collect();
    let mut out = String::new();
    if !said.is_empty() {
        out.push_str(&format!("The person says: {}. ", said.join(", ")));
    }
    out.push_str(o.note.trim());
    out
}

struct Guard;
impl Drop for Guard {
    fn drop(&mut self) {
        RUNNING.store(false, Ordering::SeqCst);
    }
}

fn timings_path() -> std::path::PathBuf {
    crate::journal_path().with_file_name("scan-timings.json")
}

/// Keeps the step timings of the latest scan, redacted, so the About page can show them without scanning again.
/// A write failure is ignored: timings are a convenience.
fn record_timings(t: &scan::SelfTest) {
    let doc = serde_json::json!({"at": pcopti_core::scan::fmt_time(now_secs()), "selfTest": t});
    // The shared atomic writer (temp file, flush, rename), so a crash never leaves half a file.
    let _ = pcopti_core::atomic::write(&timings_path(), serde_json::to_string(&doc).unwrap_or_default().as_bytes());
}

/// The step timings of the latest scan (`{at, selfTest}`), or nothing if no scan has run yet.
#[tauri::command]
pub fn scan_timings() -> Option<serde_json::Value> {
    serde_json::from_str(&std::fs::read_to_string(timings_path()).ok()?).ok()
}

/// What the person can do about a finding: a few plain steps with Microsoft pages, or "No known safe fix.". Written by
/// hand; nothing here comes from the AI and nothing is a command.
#[tauri::command]
pub fn scan_advice(rule: String) -> Option<scan::advice::AdviceView> {
    scan::advice::advice_for(&rule)
}

/// Runs every collector step once and reports, for each, whether it worked, was not measured or failed, and how long it
/// took. Nothing is judged, applied, sent or saved: it exists so the first run on a real PC shows in one place what the
/// collector could and could not read. The text is redacted and safe to paste into a message.
#[tauri::command]
pub async fn scan_self_test() -> Result<scan::SelfTest, String> {
    if RUNNING.swap(true, Ordering::SeqCst) {
        return Err("A scan is already running.".into());
    }
    let _guard = Guard;
    use pcopti_core::applog::Level as LogLevel;
    crate::app_log::write(LogLevel::Info, "Scan started.");
    let collected = match crate::blocking(pcopti_win::collector::collect).await {
        Ok(c) => c,
        Err(e) => {
            crate::app_log::write(LogLevel::Error, &format!("The scan could not run: {e}"));
            return Err(e);
        }
    };
    let file: FactFile = serde_json::from_str(&collected.facts_json).map_err(|e| format!("The scan result could not be read: {e}"))?;
    let private: Vec<String> = ["USERNAME", "COMPUTERNAME", "USERDOMAIN"].iter().filter_map(|k| std::env::var(k).ok()).collect();
    let t = scan::self_test(&file, &private);
    record_timings(&t);
    Ok(t)
}

#[tauri::command]
pub async fn scan_collect(options: Options) -> Result<Collect, String> {
    if RUNNING.swap(true, Ordering::SeqCst) {
        return Err("A scan is already running.".into());
    }
    let _guard = Guard;
    let collected = crate::blocking(pcopti_win::collector::collect).await?;
    let file: FactFile = serde_json::from_str(&collected.facts_json).map_err(|e| format!("The scan result could not be read: {e}"))?;
    let now = now_secs();
    let private: Vec<String> = ["USERNAME", "COMPUTERNAME", "USERDOMAIN"].iter().filter_map(|k| std::env::var(k).ok()).collect();
    record_timings(&scan::self_test(&file, &private));
    // One readable line per check that could not be read, in Lathe's own log. A write failure is ignored.
    let _ = pcopti_win::failure_log::write(&crate::journal_path().with_file_name("lathe.log"), &pcopti_core::failure_log::lines(&file));
    let report = scan::evaluate(&file, now);
    let steps = scan::manual_steps();
    let key_saved = if options.ai { crate::blocking(pcopti_win::secret::is_saved).await.unwrap_or(false) } else { false };
    let input = scan::build_input(&file, &report, now, &scan::catalog(&steps), &description(&options));
    let sent = (options.ai && key_saved).then(|| input.as_ref().map(|i| i.to_json())).flatten();
    let mut view = scan::view(&file, &report, input.as_ref(), now, sent.clone().unwrap_or_default());
    crate::app_log::write(pcopti_core::applog::Level::Info, &format!("Scan finished: {} findings, {} checks not read.", view.findings.len(), report.not_checked.len()));
    // Ignored findings move to their own list, and an ignored finding is never fixed behind the person's back.
    let applied = ignore_list().apply(&mut view.findings, now);
    let claude_status = if !options.ai { "off" } else if !key_saved { "nokey" } else { "ok" };
    // At "fix automatically" and "fix and tell me after", eligible fixes apply now. At "ask first" and "off"
    // nothing changes until the person presses the button.
    let mut fix_notes = Vec::new();
    let eligible = view.findings.iter().any(|f| f.handling == "auto");
    if eligible && matches!(level(), Level::Auto | Level::Tell) && !fixes::scanned_before(&record_path()) {
        // The first scan on a PC changes nothing by itself: the person sees what would be fixed and presses Fix.
        fix_notes.push("This is the first scan on this PC, so nothing was changed. Press Fix to apply what is listed. Later scans follow your Automatic fixes setting.".to_string());
    } else if eligible && fixes::may_apply_by_itself(level(), &record_path()) {
        let f = file.clone();
        let shown: Vec<String> = view.findings.iter().filter(|x| x.handling == "auto").map(|x| x.id.clone()).collect();
        match crate::blocking(move || apply_now(&f, Some(&shown), true)).await {
            Ok(done) => {
                view.game_running = done.game_running;
                for r in &done.results {
                    if let Some(f) = view.findings.iter_mut().find(|f| f.id == r.id) {
                        f.state = r.state;
                    }
                    fix_notes.extend(r.notes.clone());
                }
            }
            Err(e) => fix_notes.push(format!("Fixes were not applied: {e}")),
        }
    }
    // Recorded only now that the scan completed. A failure to save it just means the next scan counts as the first.
    // A scan that was stopped part-way is shown but never remembered: later scans must not be compared with it,
    // and it must not raise or clear alerts either.
    if !file.scan.partial {
        crate::history::remember_scan(&file, &report);
        if let Some(note) = crate::alerts::sync_from_scan(&view.findings, &report, &file) {
            fix_notes.push(note);
        }
        let _ = fixes::mark_scanned(&record_path());
    }
    *SESSION.lock().unwrap() = Some(Session { file, report, input, now });
    Ok(Collect { report: view, sent_text: sent, claude_status, ignored: applied.ignored, reappeared: applied.reappeared, fix_notes })
}

/// The Windows errors that keep coming back, from the last scan. Counts only; never a verdict or a fix.
#[tauri::command]
pub fn get_error_digest() -> Result<scan::ErrorDigest, String> {
    let s = SESSION.lock().map_err(|_| "The last scan could not be read.".to_string())?;
    let s = s.as_ref().ok_or_else(|| "Run a scan first.".to_string())?;
    Ok(scan::error_digest(&scan::Facts::new(&s.file, s.now)))
}

/// The programs that start with Windows and who signed each file, from the last scan. Information only; no verdicts.
#[tauri::command]
pub fn get_startup_entries() -> Result<scan::StartupList, String> {
    let s = SESSION.lock().map_err(|_| "The last scan could not be read.".to_string())?;
    let s = s.as_ref().ok_or_else(|| "Run a scan first.".to_string())?;
    Ok(scan::startup_entries(&scan::Facts::new(&s.file, s.now)))
}

/// The parts of this PC by model name, from the last scan. Names only: no serial numbers, MAC or IP addresses.
#[tauri::command]
pub fn get_device_inventory() -> Result<scan::DeviceInventory, String> {
    let s = SESSION.lock().map_err(|_| "The last scan could not be read.".to_string())?;
    let s = s.as_ref().ok_or_else(|| "Run a scan first.".to_string())?;
    Ok(scan::device_inventory(&scan::Facts::new(&s.file, s.now)))
}

/// Windows' own Reliability Monitor records per day, from the last scan. Counts only; never a verdict.
#[tauri::command]
pub fn get_reliability_timeline() -> Result<scan::ReliabilityTimeline, String> {
    let s = SESSION.lock().map_err(|_| "The last scan could not be read.".to_string())?;
    let s = s.as_ref().ok_or_else(|| "Run a scan first.".to_string())?;
    Ok(scan::reliability_timeline(&scan::Facts::new(&s.file, s.now)))
}

/// How long each recent Windows start took, from the last scan. Numbers only; never a verdict.
#[tauri::command]
pub fn get_boot_history() -> Result<scan::BootHistory, String> {
    let s = SESSION.lock().map_err(|_| "The last scan could not be read.".to_string())?;
    let s = s.as_ref().ok_or_else(|| "Run a scan first.".to_string())?;
    Ok(scan::boot_history(&scan::Facts::new(&s.file, s.now)))
}

fn known_dir() -> std::path::PathBuf {
    crate::journal_path().with_file_name("known-issues")
}

/// The list to use: a downloaded one if it verifies and is not older than the shipped one, else the shipped one.
fn known_list() -> Result<scan::known_download::Chosen, String> {
    let cached = pcopti_win::known_list::load_cached(&known_dir());
    scan::known_download::choose(cached.as_ref().map(|(l, s)| (l.as_slice(), s.as_slice()))).map_err(|e| format!("The known-issue list could not be read: {e}"))
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct KnownListStatus {
    /// "shipped" or "downloaded".
    source: &'static str,
    checked_on: String,
    /// Why a downloaded list is not in use, in plain words.
    note: Option<&'static str>,
}

/// Which list is in use and why. Local only.
#[tauri::command]
pub fn scan_known_status() -> Result<KnownListStatus, String> {
    let c = known_list()?;
    Ok(KnownListStatus { source: if c.from == scan::known_download::From::Downloaded { "downloaded" } else { "shipped" }, checked_on: c.list.checked_on, note: c.note })
}

/// Downloads a newer list. Only the person's click should call this. Returns the status after.
#[tauri::command]
pub async fn scan_known_update() -> Result<KnownListStatus, String> {
    crate::blocking(|| pcopti_win::known_list::refresh(&known_dir()).map(|_| ())).await?;
    scan_known_status()
}

/// Problems that others have reported for setups like this one, from the list shipped with Lathe. Local only.
#[tauri::command]
pub fn get_known_issues() -> Result<scan::KnownReport, String> {
    let list = known_list()?.list;
    let s = SESSION.lock().map_err(|_| "The last scan could not be read.".to_string())?;
    let s = s.as_ref().ok_or_else(|| "Run a scan first.".to_string())?;
    Ok(scan::known_report(&list, &scan::Facts::new(&s.file, s.now)))
}

#[tauri::command]
pub async fn scan_claude() -> Result<ClaudeAnswer, String> {
    let (file, input, now) = {
        let s = SESSION.lock().unwrap();
        let s = s.as_ref().ok_or("There is no scan to explain. Run a scan first.")?;
        (s.file.clone(), s.input.clone(), s.now)
    };
    let key = crate::blocking(pcopti_win::secret::load).await?.ok_or("No Claude key is saved.")?;
    // Keep a local record of exactly this text before it leaves. If the record cannot be kept, nothing is sent.
    if let Some(i) = input.as_ref() {
        let line = pcopti_core::sent_log::entry(&pcopti_win::now_local(), "opus", &i.to_json());
        let kept = crate::blocking(move || write_sent_log(&line)).await;
        if kept.is_err() {
            return Ok(ClaudeAnswer { opinions: vec![], claude: "failed", note: Some("Lathe could not keep its own record of what it sends, so it sent nothing.".into()) });
        }
    }
    let transport = AnthropicTransport::new(key);
    match analyse(&transport, Model::Opus, input.as_ref()).await {
        Analysis::Done { checked, .. } => {
            let opinions = scan::opinions(&checked, &file, now, &scan::manual_steps());
            Ok(ClaudeAnswer { opinions, claude: "ok", note: None })
        }
        Analysis::NotRun { why, .. } => Ok(ClaudeAnswer { opinions: vec![], claude: "failed", note: Some(why.message().into()) }),
    }
}

fn sent_log_path() -> std::path::PathBuf {
    crate::journal_path().with_file_name("ai-sent.jsonl")
}

fn write_sent_log(line: &str) -> Result<(), String> {
    let path = sent_log_path();
    if let Some(dir) = path.parent() {
        std::fs::create_dir_all(dir).map_err(|e| e.to_string())?;
    }
    let old = std::fs::read_to_string(&path).unwrap_or_default();
    std::fs::write(&path, pcopti_core::sent_log::append(&old, line)).map_err(|e| e.to_string())
}

/// What was sent to the AI and when, newest first. Read from a local file; nothing is sent.
#[tauri::command]
pub async fn scan_sent_log() -> Result<Vec<pcopti_core::sent_log::SentEntry>, String> {
    crate::blocking(|| Ok(pcopti_core::sent_log::read(&std::fs::read_to_string(sent_log_path()).unwrap_or_default()))).await
}

fn ignore_path() -> std::path::PathBuf {
    crate::journal_path().with_file_name("ignored-findings.json")
}

fn ignore_list() -> scan::IgnoreList {
    scan::IgnoreList::parse(&std::fs::read_to_string(ignore_path()).unwrap_or_default())
}

fn save_ignore_list(l: &scan::IgnoreList) -> Result<(), String> {
    let path = ignore_path();
    if let Some(dir) = path.parent() {
        std::fs::create_dir_all(dir).map_err(|e| e.to_string())?;
    }
    let tmp = path.with_extension("json.tmp");
    std::fs::write(&tmp, l.to_json()).map_err(|e| e.to_string())?;
    std::fs::rename(&tmp, path).map_err(|e| e.to_string())
}

/// Ignores one finding of the last scan, with a reason and an optional date to look again (`YYYY-MM-DD`).
#[tauri::command]
pub fn scan_ignore(id: String, reason: String, revisit_on: Option<String>) -> Result<(), String> {
    let finding = {
        let s = SESSION.lock().unwrap();
        let s = s.as_ref().ok_or("There is no scan to ignore a finding from. Run a scan first.")?;
        scan::view(&s.file, &s.report, s.input.as_ref(), s.now, String::new()).findings.into_iter().find(|f| f.id == id).ok_or("That finding is not in the last scan.")?
    };
    let mut list = ignore_list();
    list.ignore(&finding, &reason, revisit_on.as_deref(), now_secs())?;
    save_ignore_list(&list)
}

/// Stops ignoring a finding. Returns whether it was on the list.
#[tauri::command]
pub fn scan_unignore(id: String) -> Result<bool, String> {
    let mut list = ignore_list();
    let was = list.unignore(&id);
    if was {
        save_ignore_list(&list)?;
    }
    Ok(was)
}

/// Stops the collector if a scan is running. Harmless otherwise.
#[tauri::command]
pub fn scan_cancel() {
    pcopti_win::collector::cancel();
}

// ---------------------------------------------------------------- automatic fixes

/// Whether this PC has finished a scan before; see `fixes::may_apply_by_itself`.
fn record_path() -> std::path::PathBuf {
    crate::journal_path().with_file_name("scan-record.json")
}

fn settings_path() -> std::path::PathBuf {
    crate::journal_path().with_file_name("scan-settings.json")
}

/// The saved setting; see `fixes::level_from_file` for what a missing or damaged file means.
fn level() -> Level {
    fixes::level_from_file(&settings_path())
}

#[tauri::command]
pub fn scan_get_level() -> &'static str {
    level().name()
}

#[tauri::command]
pub fn scan_set_level(level: String) -> Result<(), String> {
    let l = Level::parse(&level).ok_or("Not one of the choices.")?;
    let path = settings_path();
    pcopti_core::data_backup::guard(&path)?;
    pcopti_core::schema::save(&path, &serde_json::json!({ "level": l.name() }), "scan setting", false)
}

#[derive(Serialize)]
pub struct FindingResult {
    id: String,
    /// fixed | fixed-auto | waiting | open (as in `FixState` on the screen)
    state: &'static str,
    notes: Vec<String>,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ApplyDone {
    results: Vec<FindingResult>,
    game_running: bool,
}

fn describe(o: &Outcome) -> String {
    match o {
        Outcome::Applied { .. } => "Changed and logged.".into(),
        Outcome::Waiting(w) | Outcome::Asked(w) | Outcome::Skipped(w) => (*w).into(),
        Outcome::Failed(e) => format!("Could not change it: {e}"),
    }
}

/// Applies the eligible fixes (all of them, or those under the given findings). `automatic` is true when the
/// scan did it by itself and false when the person pressed the button. The rules run again on the kept facts
/// from this scan, so a scan past the freshness limit allows nothing, and the live checks, one restore point,
/// journal-first writing and read-back all happen in `scan::apply::run`.
fn apply_now(file: &FactFile, only: Option<&[String]>, automatic: bool) -> Result<ApplyDone, String> {
    let _guard = crate::WRITE_LOCK.lock().map_err(|_| "Another change is running".to_string())?;
    // A scan that was stopped part-way proves too little to change anything on.
    if file.scan.partial {
        return Ok(ApplyDone { results: vec![], game_running: false });
    }
    let report = scan::evaluate(file, now_secs());
    let fix_ids: Vec<String> = report
        .automatic_fixes
        .iter()
        .filter(|f| only.is_none_or(|ids| fixes::finding_for(f).is_some_and(|fd| ids.iter().any(|i| i == fd))))
        .cloned()
        .collect();
    if fix_ids.is_empty() {
        return Ok(ApplyDone { results: vec![], game_running: false });
    }
    let env = pcopti_win::apply_probe::environment(!crate::watcher::status().running.is_empty());
    let path = crate::journal_path();
    // A log that cannot be read is an error, never an empty log.
    let mut journal = Journal::try_load(&path)?;
    let mut reg = pcopti_win::winreg_impl::WinRegistry;
    if journal.settle(&reg)? {
        journal.save(&path)?;
    }
    let out = fixes::run(
        &fix_ids,
        &env,
        &mut reg,
        &mut journal,
        &pcopti_win::now_local(),
        &mut |j| j.save(&path),
        // restore.rs recognises this prefix as one of the app's own points.
        &mut |n| pcopti_win::restore::create(&format!("PC-Opti: before {n} {}", if n == 1 { "change" } else { "changes" })),
    );
    journal.save(&path)?;
    let mut by_finding: HashMap<&'static str, Vec<&Outcome>> = HashMap::new();
    for (fix, o) in &out {
        if let Some(f) = fixes::finding_for(fix) {
            by_finding.entry(f).or_default().push(o);
        }
    }
    let mut results: Vec<FindingResult> = by_finding
        .into_iter()
        .map(|(id, os)| {
            let state = fixes::finding_state(&os, automatic);
            let notes = os.iter().filter(|o| !matches!(o, Outcome::Applied { .. })).map(|o| describe(o)).collect();
            FindingResult { id: id.to_string(), state, notes }
        })
        .collect();
    results.sort_by(|a, b| a.id.cmp(&b.id));
    Ok(ApplyDone { results, game_running: env.game_running == Some(true) })
}

/// The person pressed "Fix": applies the eligible fixes under the findings they chose, whatever the setting.
#[tauri::command]
pub async fn scan_apply_fixes(ids: Vec<String>) -> Result<ApplyDone, String> {
    let file = {
        let s = SESSION.lock().unwrap();
        s.as_ref().ok_or("There is no scan. Run a scan first.")?.file.clone()
    };
    let asked = ids.len();
    let done = crate::blocking(move || apply_now(&file, Some(&ids), false)).await;
    match &done {
        Ok(d) => crate::app_log::write(pcopti_core::applog::Level::Info, &format!("Fix pressed for {asked} finding(s): {} answered.", d.results.len())),
        Err(e) => crate::app_log::write(pcopti_core::applog::Level::Error, &format!("Fix pressed for {asked} finding(s) but it failed: {e}")),
    }
    done
}

/// Undoes every fix under a finding through the undo log. After this, Lathe leaves that setting alone.
#[tauri::command]
pub async fn scan_undo_fix(id: String) -> Result<usize, String> {
    let rule = id.clone();
    let result = crate::blocking(move || {
        let _guard = crate::WRITE_LOCK.lock().map_err(|_| "Another change is running".to_string())?;
        let path = crate::journal_path();
        let mut journal = Journal::try_load(&path)?;
        let mut reg = pcopti_win::winreg_impl::WinRegistry;
        if journal.settle(&reg)? {
            journal.save(&path)?;
        }
        let mut undone = 0;
        let mut first_error = None;
        for fix in fixes::fixes_of(&id) {
            let Some(tweak) = fixes::tweak_for(fix) else { continue };
            match pcopti_core::journal::revert_tweak(&mut reg, &mut journal, tweak) {
                Ok(n) => undone += n,
                Err(e) => first_error = first_error.or(Some(e)),
            }
        }
        journal.save(&path)?;
        match first_error {
            Some(e) => Err(e),
            None => Ok(undone),
        }
    })
    .await;
    match &result {
        Ok(n) => crate::app_log::write(pcopti_core::applog::Level::Info, &format!("Undid the fix for {rule}: {n} setting(s) put back.")),
        Err(e) => crate::app_log::write(pcopti_core::applog::Level::Error, &format!("Undoing the fix for {rule} failed: {e}")),
    }
    result
}

#[derive(Serialize)]
pub struct LeftAlone {
    id: String,
    title: &'static str,
}

/// Findings whose fix the person undid, so Lathe no longer applies it by itself.
#[tauri::command]
pub async fn scan_left_alone() -> Result<Vec<LeftAlone>, String> {
    crate::blocking(|| {
        let journal = Journal::try_load(&crate::journal_path())?;
        let mut out: Vec<LeftAlone> = Vec::new();
        for entry in journal.entries.iter().filter(|e| e.reverted) {
            let finding = ["crash.no-evidence", "svc.disabled"].into_iter().find(|f| fixes::fixes_of(f).iter().filter_map(|x| fixes::tweak_for(x)).any(|t| t == entry.tweak_id));
            if let Some(f) = finding {
                if !out.iter().any(|o| o.id == f) {
                    out.push(LeftAlone { id: f.to_string(), title: scan::finding_title(f) });
                }
            }
        }
        Ok(out)
    })
    .await
}

// ---------------------------------------------------------------- support report and crash groups

/// The view of the last scan, if there is one. Used by the data export.
pub(crate) fn last_view() -> Option<ScanReportView> {
    let s = SESSION.lock().ok()?;
    let s = s.as_ref()?;
    Some(scan::view(&s.file, &s.report, s.input.as_ref(), s.now, String::new()))
}

/// Builds the redacted report from the last scan. Used for the preview and again, from scratch, when it is saved.
fn build_support_report() -> Result<String, String> {
    let s = SESSION.lock().unwrap();
    let s = s.as_ref().ok_or("There is no scan to report on. Run a scan first.")?;
    let view = scan::view(&s.file, &s.report, s.input.as_ref(), s.now, String::new());
    // Names that are personal on this PC and must not appear anywhere in the report.
    let private: Vec<String> = ["USERNAME", "COMPUTERNAME", "USERDOMAIN"].iter().filter_map(|k| std::env::var(k).ok()).collect();
    Ok(scan::support_report(&view, env!("CARGO_PKG_VERSION"), &private))
}

/// The redacted support report for the last scan, as text for a preview. Nothing is sent anywhere.
#[tauri::command]
pub fn scan_support_report() -> Result<String, String> {
    build_support_report()
}

/// Saves the report into the person's Downloads folder and returns where. The report is built again here from the
/// last scan and redacted, so what is written never depends on text the web view sends: `_text` is accepted only
/// so an older screen that still sends it keeps working, and is ignored. The file is created new, never over an
/// existing one.
#[tauri::command]
pub fn save_support_report(_text: Option<String>) -> Result<String, String> {
    write_download("Lathe-support-report", "txt", &build_support_report()?)
}

/// Writes `text` as a new file in Downloads and returns its path. Never replaces a file: a taken name gets a number.
fn write_download(prefix: &str, ext: &str, text: &str) -> Result<String, String> {
    use std::io::Write;
    let home = std::env::var_os("USERPROFILE").or_else(|| std::env::var_os("HOME")).ok_or("Could not find your user folder.")?;
    let dir = std::path::PathBuf::from(home).join("Downloads");
    std::fs::create_dir_all(&dir).map_err(|e| format!("Could not open Downloads: {e}"))?;
    let stamp = pcopti_win::now_local().replace([' ', ':'], "-");
    for n in 0..100 {
        let name = if n == 0 { format!("{prefix}-{stamp}.{ext}") } else { format!("{prefix}-{stamp}-{n}.{ext}") };
        let path = dir.join(name);
        match std::fs::OpenOptions::new().write(true).create_new(true).open(&path) {
            Ok(mut f) => {
                f.write_all(text.as_bytes()).map_err(|e| format!("Could not save the file: {e}"))?;
                return Ok(path.display().to_string());
            }
            Err(e) if e.kind() == std::io::ErrorKind::AlreadyExists => continue,
            Err(e) => return Err(format!("Could not save the file: {e}")),
        }
    }
    Err("Could not find a free file name in Downloads.".into())
}

/// The scan report as Markdown (`"md"`) or one HTML page (`"html"`), redacted, built from the last scan. This is the
/// preview: the saved file is built again by `scan_report_save`, so what is written never depends on the web view.
fn build_report(format: &str) -> Result<(String, &'static str), String> {
    let s = SESSION.lock().unwrap();
    let s = s.as_ref().ok_or("There is no scan to report on. Run a scan first.")?;
    let view = scan::view(&s.file, &s.report, s.input.as_ref(), s.now, String::new());
    let private: Vec<String> = ["USERNAME", "COMPUTERNAME", "USERDOMAIN"].iter().filter_map(|k| std::env::var(k).ok()).collect();
    match format {
        "md" => Ok((scan::report_markdown(&view, env!("CARGO_PKG_VERSION"), &private), "md")),
        "html" => Ok((scan::report_html(&view, env!("CARGO_PKG_VERSION"), &private), "html")),
        _ => Err("Choose Markdown or HTML.".into()),
    }
}

#[tauri::command]
pub fn scan_report_text(format: String) -> Result<String, String> {
    build_report(&format).map(|(t, _)| t)
}

/// Saves the report into Downloads and returns where. Nothing is uploaded.
#[tauri::command]
pub fn scan_report_save(format: String) -> Result<String, String> {
    let (text, ext) = build_report(&format)?;
    write_download("Lathe-scan-report", ext, &text)
}

#[derive(serde::Serialize)]
#[serde(rename_all = "camelCase")]
pub struct CrashGroupView {
    program: String,
    is_game: bool,
    count: usize,
    first: String,
    last: String,
    module_note: Option<String>,
    exception_note: Option<String>,
    driver_resets: usize,
}

/// Program crashes of the last 30 days from the last scan, grouped by program and module: games first, then the
/// newest. The notes are hedged sentences meant to be shown as written.
#[tauri::command]
pub async fn scan_crash_groups() -> Result<Vec<CrashGroupView>, String> {
    let (file, now) = {
        let s = SESSION.lock().unwrap();
        let s = s.as_ref().ok_or("There is no scan to explain. Run a scan first.")?;
        (s.file.clone(), s.now)
    };
    // A failure to list games just means no program is marked as a game.
    let games: Vec<String> = crate::blocking(|| Ok(pcopti_win::games::scan().unwrap_or_default())).await?.into_iter().map(|g| g.exe).filter(|e| !e.is_empty()).collect();
    let facts = scan::Facts::new(&file, now);
    let mut groups = scan::app_crash_groups(&facts, 30, &games);
    groups.sort_by(|a, b| b.is_game.cmp(&a.is_game).then(b.last.cmp(&a.last)));
    Ok(groups
        .into_iter()
        .map(|g| CrashGroupView {
            program: g.app,
            is_game: g.is_game,
            count: g.count,
            first: scan::fmt_time(g.first),
            last: scan::fmt_time(g.last),
            module_note: Some(g.module_text).filter(|t| !t.is_empty()),
            exception_note: Some(g.exception_text).filter(|t| !t.is_empty()),
            driver_resets: g.near_gpu_reset,
        })
        .collect())
}

#[derive(serde::Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ProblemDayView {
    day: String,
    program: String,
    is_game: bool,
    crashes: usize,
    hangs: usize,
}

/// Program crashes and hangs of the last 30 days from the last scan, counted per program per day, newest day first.
/// Counts only: no module, no cause, no advice.
#[tauri::command]
pub async fn scan_crash_timeline() -> Result<Vec<ProblemDayView>, String> {
    let (file, now) = {
        let s = SESSION.lock().unwrap();
        let s = s.as_ref().ok_or("There is no scan to explain. Run a scan first.")?;
        (s.file.clone(), s.now)
    };
    let games: Vec<String> = crate::blocking(|| Ok(pcopti_win::games::scan().unwrap_or_default())).await?.into_iter().map(|g| g.exe).filter(|e| !e.is_empty()).collect();
    let facts = scan::Facts::new(&file, now);
    Ok(scan::app_problem_timeline(&facts, 30, &games)
        .into_iter()
        .map(|d| ProblemDayView { day: d.day, program: d.app, is_game: d.is_game, crashes: d.crashes, hangs: d.hangs })
        .collect())
}

// ---------------------------------------------------------------- "This was wrong"

fn feedback_path() -> std::path::PathBuf {
    crate::journal_path().with_file_name("scan-feedback.json")
}

fn feedback_list() -> scan::Feedback {
    scan::Feedback::parse(&std::fs::read_to_string(feedback_path()).unwrap_or_default())
}

fn save_feedback(f: &scan::Feedback) -> Result<(), String> {
    pcopti_core::atomic::write(&feedback_path(), f.to_json().as_bytes())
}

fn feedback_private() -> Vec<String> {
    ["USERNAME", "COMPUTERNAME", "USERDOMAIN"].iter().filter_map(|k| std::env::var(k).ok()).collect()
}

/// "This was wrong" for one finding of the last scan, with the person's reason. Stored on this PC only.
#[tauri::command]
pub fn scan_feedback_add(id: String, reason: String) -> Result<(), String> {
    let finding = {
        let s = SESSION.lock().unwrap();
        let s = s.as_ref().ok_or("There is no scan to report on. Run a scan first.")?;
        scan::view(&s.file, &s.report, s.input.as_ref(), s.now, String::new()).findings.into_iter().find(|f| f.id == id).ok_or("That finding is not in the last scan.")?
    };
    let mut list = feedback_list();
    list.add(&finding, &reason, now_secs())?;
    save_feedback(&list)
}

/// What was reported, oldest first, for a list with a Remove button on each line.
#[tauri::command]
pub fn scan_feedback_list() -> Vec<scan::FeedbackEntry> {
    feedback_list().entries
}

#[tauri::command]
pub fn scan_feedback_remove(index: usize) -> Result<bool, String> {
    let mut list = feedback_list();
    let was = list.remove(index);
    if was {
        save_feedback(&list)?;
    }
    Ok(was)
}

/// The export as redacted JSON text, for a preview before anything is written. Nothing is sent.
#[tauri::command]
pub fn scan_feedback_text() -> String {
    feedback_list().export_json(env!("CARGO_PKG_VERSION"), &feedback_private())
}

/// Writes the export to the file the person picked. The path is checked, the text is rebuilt here, and an existing
/// file is never replaced.
#[tauri::command]
pub fn scan_feedback_save(path: String) -> Result<String, String> {
    use std::io::Write;
    let sys: Vec<String> = ["WINDIR", "ProgramFiles", "ProgramFiles(x86)", "ProgramData"].iter().filter_map(|k| std::env::var(k).ok()).collect();
    let sys_refs: Vec<&str> = sys.iter().map(String::as_str).collect();
    pcopti_core::data_export::check_save_path(&path, "json", &sys_refs)?;
    let mut f = std::fs::OpenOptions::new().write(true).create_new(true).open(&path).map_err(|e| {
        if e.kind() == std::io::ErrorKind::AlreadyExists { "That file already exists. Pick a new name.".to_string() } else { format!("Could not save the file: {e}") }
    })?;
    f.write_all(scan_feedback_text().as_bytes()).map_err(|e| format!("Could not save the file: {e}"))?;
    Ok(path)
}

/// Whether Microsoft still supports this PC's version of Windows, from the last scan's build and edition. `None` when
/// there is nothing to say (no scan yet, or Windows 11, which is not covered). Read-only; the dates are data in the app
/// with their source, check date and expiry, and nothing is fetched.
#[tauri::command]
pub fn scan_windows_support() -> Option<scan::win_support::SupportCard> {
    let s = SESSION.lock().unwrap();
    let s = s.as_ref()?;
    scan::win_support::card_for_scan(&s.file, now_secs())
}

/// Whether Windows is waiting for a restart, and why. Read-only. The screens use it to say "restart first for a fair
/// result" before a benchmark or before a change is applied.
#[tauri::command]
pub async fn get_pending_restart() -> Result<pcopti_core::scan::apply::PendingRestart, String> {
    crate::blocking(|| Ok(pcopti_win::apply_probe::pending_restart())).await
}
