//! The collector self-test: what each collector step did on this PC, in one place, for the first real run.
//!
//! It reads only the status the collector already writes (id, state, time, a short note) and the facts that
//! step was meant to produce. Nothing in it is a judgement about the PC. A step that did not finish says
//! "not measured", never "fine".

use super::fact::{FactFile, FactState};
use super::redact_with as redact_text;
use serde::Serialize;

/// Longest note kept, in characters.
const MAX_NOTE: usize = 160;
/// The collector's own limits, in milliseconds. A test keeps these equal to the defaults in `collect.ps1`.
pub const COLLECTOR_LIMIT_MS: u64 = 45_000;
pub const TOTAL_BUDGET_MS: u64 = 150_000;

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct SelfTestStep {
    pub id: String,
    /// `worked`, `not measured` (timed out, skipped, or denied) or `error`.
    pub result: &'static str,
    /// The collector's own state: `ok`, `timeout`, `skipped`, `error` or `missing` (no status was written).
    pub state: String,
    pub ms: u64,
    /// Facts this step should write, and how many of them came back read.
    pub facts_expected: usize,
    pub facts_read: usize,
    /// Its share of the time all steps took together, in whole percent.
    pub share_percent: u32,
    /// It used at least four fifths of its own limit, so a slower PC would see it time out.
    pub near_limit: bool,
    /// Cleaned and shortened; names and addresses removed.
    pub note: Option<String>,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct SelfTest {
    pub steps: Vec<SelfTestStep>,
    pub total_ms: u64,
    /// The time the whole scan may take, and how much of it the steps used, in whole percent.
    pub budget_ms: u64,
    pub used_percent: u32,
    /// The step that took longest, with its time.
    pub slowest: Option<(String, u64)>,
    pub worked: usize,
    pub not_measured: usize,
    pub errors: usize,
    /// The report as plain text for pasting into a message. Redacted.
    pub text: String,
}

fn clean_note(s: &str, private: &[String]) -> Option<String> {
    let flat: String = s.chars().map(|c| if c.is_control() { ' ' } else { c }).collect();
    let flat = flat.split_whitespace().collect::<Vec<_>>().join(" ");
    if flat.is_empty() {
        return None;
    }
    let cut: String = flat.chars().take(MAX_NOTE).collect();
    Some(redact_text(&cut, private))
}

/// Builds the summary from a scan's facts file. `private` are words to remove from text (user, PC and domain names).
pub fn summarize(file: &FactFile, private: &[String]) -> SelfTest {
    let mut steps = Vec::new();
    for c in &file.collectors {
        let owned: Vec<_> = file.facts.iter().filter(|f| c.owns_id(&f.id)).collect();
        let read = owned.iter().filter(|f| f.state == FactState::Ok).count();
        let state = if c.state.is_empty() { "missing".to_string() } else { c.state.clone() };
        let result = match state.as_str() {
            "ok" if owned.is_empty() || read > 0 => "worked",
            "ok" => "not measured",
            "error" => "error",
            _ => "not measured",
        };
        steps.push(SelfTestStep { id: redact_text(&c.id, private), result, state, ms: c.ms, facts_expected: owned.len(), facts_read: read, share_percent: 0, near_limit: c.ms * 5 >= COLLECTOR_LIMIT_MS * 4, note: c.note.as_deref().and_then(|n| clean_note(n, private)) });
    }
    let total_ms: u64 = steps.iter().map(|s| s.ms).sum();
    for s in steps.iter_mut() {
        s.share_percent = if total_ms == 0 { 0 } else { (s.ms * 100 / total_ms) as u32 };
    }
    let slowest = steps.iter().max_by_key(|s| s.ms).filter(|s| s.ms > 0).map(|s| (s.id.clone(), s.ms));
    let used_percent = (total_ms * 100 / TOTAL_BUDGET_MS) as u32;
    let count = |r: &str| steps.iter().filter(|s| s.result == r).count();
    let (worked, not_measured, errors) = (count("worked"), count("not measured"), count("error"));
    let mut text = format!("Lathe collector self-test: {worked} worked, {not_measured} not measured, {errors} with an error, {total_ms} ms in total ({used_percent}% of the {} s the scan may take).\n", TOTAL_BUDGET_MS / 1000);
    if let Some((id, ms)) = &slowest {
        text.push_str(&format!("Slowest step: {id}, {ms} ms.\n"));
    }
    if steps.is_empty() {
        text.push_str("The scan wrote no step status, so nothing can be said about the steps.\n");
    }
    for s in &steps {
        text.push_str(&format!("- {}: {} ({} ms, {}% of the time{}, {} of {} facts read){}\n", s.id, s.result, s.ms, s.share_percent, if s.near_limit { ", close to its limit" } else { "" }, s.facts_read, s.facts_expected, s.note.as_deref().map(|n| format!(" - {n}")).unwrap_or_default()));
    }
    SelfTest { steps, total_ms, budget_ms: TOTAL_BUDGET_MS, used_percent, slowest, worked, not_measured, errors, text }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn file() -> FactFile {
        let fact = |id: &str, state: &str| json!({"id": id, "state": state, "source": "t", "readAt": "2026-12-22T12:00:00Z", "observedAt": null, "privacy": "send", "policy": null, "note": null, "value": 1});
        serde_json::from_value(json!({"format": "pcopti.facts", "version": 1,
            "scan": {"startedAt": "2026-12-22T11:59:51Z", "finishedAt": "2026-12-22T12:00:00Z", "windowDays": 30, "utcOffsetMinutes": 0, "elevated": true, "collectorVersion": "1.0.0"},
            "collectors": [
                {"id": "system", "state": "ok", "ms": 1200, "note": null, "owns": ["sys.*"]},
                {"id": "crash.events", "state": "timeout", "ms": 45000, "note": "Get-WinEvent on C:\\Users\\Louis\\x took too long\nLOUIS-PC", "owns": ["gpu.timeout"]},
                {"id": "storage", "state": "skipped", "ms": 0, "note": "total time budget used up", "owns": ["disk.event#153"]},
                {"id": "wifi", "state": "error", "ms": 300, "note": "x".repeat(400), "owns": ["wifi.*"]},
                {"id": "empty", "state": "ok", "ms": 5, "note": null, "owns": ["net.*"]}
            ],
            "aliases": {}, "facts": [fact("sys.a", "ok"), fact("sys.b", "ok"), fact("net.x", "denied")]})).unwrap()
    }

    #[test]
    fn every_step_says_worked_not_measured_or_error_with_its_time() {
        let t = summarize(&file(), &[]);
        let by = |id: &str| t.steps.iter().find(|s| s.id == id).unwrap();
        assert_eq!((by("system").result, by("system").ms, by("system").facts_read, by("system").facts_expected), ("worked", 1200, 2, 2));
        assert_eq!(by("crash.events").result, "not measured");
        assert_eq!(by("storage").result, "not measured");
        assert_eq!(by("wifi").result, "error");
        assert_eq!(by("empty").result, "not measured", "a step that says ok but returned nothing it should have is not a pass");
        assert_eq!((t.worked, t.not_measured, t.errors, t.total_ms), (1, 3, 1, 46505));
        assert!(t.text.contains("1 worked, 3 not measured, 1 with an error"));
    }

    #[test]
    fn notes_are_one_short_clean_line_with_no_names() {
        let t = summarize(&file(), &["Louis".to_string(), "LOUIS-PC".to_string()]);
        let all = format!("{} {}", t.text, serde_json::to_string(&t.steps).unwrap());
        for gone in ["Louis", "LOUIS-PC"] {
            assert!(!all.to_lowercase().contains(&gone.to_lowercase()), "{gone} survived: {all}");
        }
        assert!(t.steps.iter().all(|s| s.note.as_deref().map_or(true, |n| n.chars().count() <= 160 && !n.contains('\n'))));
        assert!(t.text.lines().count() == 2 + t.steps.len(), "a summary line, the slowest step, and one line per step");
    }

    #[test]
    fn a_scan_with_no_step_status_says_so_instead_of_claiming_success() {
        let mut f = file();
        f.collectors.clear();
        let t = summarize(&f, &[]);
        assert_eq!((t.worked, t.steps.len()), (0, 0));
        assert!(t.text.contains("no step status"));
    }

    #[test]
    fn the_budget_report_shows_each_steps_share_the_slowest_step_and_how_close_it_ran_to_its_limit() {
        let t = summarize(&file(), &[]);
        let by = |id: &str| t.steps.iter().find(|s| s.id == id).unwrap();
        assert_eq!(t.slowest, Some(("crash.events".to_string(), 45_000)));
        assert_eq!(t.used_percent, 31);
        assert_eq!(by("crash.events").share_percent, 96);
        assert!(by("crash.events").near_limit && !by("system").near_limit);
        assert!(t.steps.iter().map(|s| s.share_percent).sum::<u32>() <= 100);
        assert!(t.text.contains("Slowest step: crash.events, 45000 ms") && t.text.contains("close to its limit"));
        let mut f = file();
        f.collectors.iter_mut().for_each(|c| c.ms = 0);
        let z = summarize(&f, &[]);
        assert!(z.slowest.is_none() && z.used_percent == 0 && z.steps.iter().all(|s| s.share_percent == 0));
    }

    #[test]
    fn the_limits_here_are_the_ones_the_collector_script_uses() {
        let script = include_str!("../../../pcopti-win/assets/collect.ps1");
        assert!(script.contains(&format!("[int]$CollectorTimeoutSeconds = {}", COLLECTOR_LIMIT_MS / 1000)));
        assert!(script.contains(&format!("[int]$TotalBudgetSeconds = {}", TOTAL_BUDGET_MS / 1000)));
    }
}
