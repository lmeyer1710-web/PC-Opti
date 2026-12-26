//! The document that is sent to the AI step, and the list of ids an answer may cite.
//!
//! One function builds it, and its text is also what the preview shows, so "what you see is what is sent" holds
//! by construction. Only facts the user has not marked local-only, and that were actually read, go in. Names
//! of programs are sent as file names only (a crash or hang record's App and Module), never as paths, and no
//! network names are sent. Device names stay in as plain JSON strings: the prompt tells the model they are
//! data, and the answer checks make sure nothing it says can start a change.

use super::fact::{FactFile, FactState, Facts, Privacy, Time};
use super::rules::Report;
use serde::Serialize;
use serde_json::Value;
use std::collections::HashSet;

const WINDOW_DAYS: i64 = 30;

/// What may leave the PC from an event fact, by fact kind (the part of the id before `#`). The collector already
/// keeps only its own list of fields; this is a second, separate list, so a field added to the collector later
/// (or one a hostile file carries) is dropped here until someone adds it on purpose. Names of networks, adapters'
/// GUIDs, device names, file names and process names are deliberately not here: no diagnosis needs them.
pub const EVENT_FIELDS: &[(&str, &[&str])] = &[
    ("crash.unclean_restart", &["BugcheckCode", "BugcheckParameter1", "BugcheckParameter2", "BugcheckParameter3", "BugcheckParameter4", "PowerButtonTimestamp", "SleepInProgress"]),
    ("crash.bugcheck", &["StopCode", "Parameters"]),
    ("crash.planned_shutdown", &["ReasonCode"]),
    ("crash.suspected_driver", &["SuspectedDriver"]),
    ("hw.whea", &["ErrorSource", "ErrorType", "ApicId", "MCABank", "MciStat"]),
    ("gpu.timeout", &["Driver"]),
    ("app.crash", &["App", "Module", "ExceptionCode"]),
    ("app.hang", &["App"]),
    ("wifi.connected", &["PHYType"]),
    ("wifi.connect_failed", &["ReasonCode", "RSSI"]),
    ("wifi.disconnected", &["ReasonCode"]),
    ("wifi.security_event", &["ReasonCode", "Dot11StatusCode"]),
    ("wifi.driver_installed", &["DriverVersion"]),
    ("dev.driver_installed", &[]),
    ("journal.change", &["TweakId"]),
    ("boot.performance", &["BootTime", "MainPathBootTime", "BootPostBootTime"]),
    ("power.resume", &["SleepTime", "WakeTime"]),
];
const GROUP_KEYS: &[&str] = &["count", "read", "truncated", "first", "last", "records"];
const RECORD_KEYS: &[&str] = &["eventId", "at", "data"];
const MAX_TEXT: usize = 200;
/// The newest records of an event group that go to the model. The group's `count` still says how many there were,
/// and `truncated` is set when records were left out. Rules see every record; only the model's copy is cut.
pub const MAX_AI_RECORDS: usize = 50;

/// The value of one fact as it may be sent: event groups keep only the structural keys and the allowed data
/// fields of their kind; any other object keeps nothing (so a new shape is not sent until it is listed);
/// strings are cut to a sensible length.
pub fn allowed_value(id: &str, v: &Value) -> Value {
    fn cut(s: &str) -> Value {
        Value::String(s.chars().take(MAX_TEXT).collect())
    }
    match v {
        Value::String(s) => cut(s),
        Value::Array(a) => Value::Array(a.iter().map(|x| match x { Value::String(s) => cut(s), Value::Number(_) | Value::Bool(_) => x.clone(), _ => Value::Null }).collect()),
        Value::Object(o) => {
            let kind = id.split('#').next().unwrap_or(id);
            let fields: &[&str] = EVENT_FIELDS.iter().find(|(k, _)| *k == kind).map_or(&[], |(_, f)| f);
            let mut out = serde_json::Map::new();
            let mut cut_records = false;
            for (k, x) in o.iter().filter(|(k, _)| GROUP_KEYS.contains(&k.as_str())) {
                if k == "records" {
                    let recs = x.as_array().map(|r| r.iter().take(MAX_AI_RECORDS).filter_map(|r| r.as_object()).map(|r| {
                        let mut rec = serde_json::Map::new();
                        for (rk, rv) in r.iter().filter(|(rk, _)| RECORD_KEYS.contains(&rk.as_str())) {
                            if rk == "data" {
                                let data: serde_json::Map<String, Value> = rv.as_object().map(|d| d.iter().filter(|(dk, _)| fields.contains(&dk.as_str())).map(|(dk, dv)| (dk.clone(), dv.as_str().map_or(Value::Null, cut))).collect()).unwrap_or_default();
                                rec.insert(rk.clone(), Value::Object(data));
                            } else {
                                rec.insert(rk.clone(), rv.clone());
                            }
                        }
                        Value::Object(rec)
                    }).collect()).unwrap_or_default();
                    cut_records |= x.as_array().is_some_and(|r| r.len() > MAX_AI_RECORDS);
                    out.insert(k.clone(), Value::Array(recs));
                } else {
                    out.insert(k.clone(), x.clone());
                }
            }
            if cut_records {
                out.insert("truncated".into(), Value::Bool(true));
            }
            Value::Object(out)
        }
        other => other.clone(),
    }
}

/// A fix or a manual step the model may point at. The wording is ours; the model only picks the id.
#[derive(Clone, Debug, Serialize)]
pub struct CatalogItem {
    pub id: String,
    pub what: String,
    /// Fixes only: 1 is safe and undoable, 2 is undoable but disruptive.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub level: Option<u8>,
}

#[derive(Clone, Debug, Default)]
pub struct Catalog {
    pub offered_fixes: Vec<CatalogItem>,
    pub manual_steps: Vec<CatalogItem>,
}

#[derive(Clone, Debug, Serialize)]
pub struct ScanInfo {
    pub now: String,
    pub window_days: i64,
    pub log_oldest: Vec<(String, String)>,
}

#[derive(Clone, Debug, Serialize)]
pub struct FindingOut {
    pub id: String,
    pub severity: &'static str,
    pub text: &'static str,
    pub evidence: Vec<String>,
}

#[derive(Clone, Debug, Serialize)]
pub struct FactOut {
    pub id: String,
    pub value: Value,
    pub observed_at: Option<String>,
}

#[derive(Clone, Debug, Serialize)]
pub struct TimelineOut {
    pub id: String,
    pub time: String,
    pub kind: &'static str,
    pub what: &'static str,
    pub fact_ids: Vec<String>,
}

#[derive(Clone, Debug, Serialize)]
pub struct NotChecked {
    pub id: String,
    pub why: &'static str,
}

#[derive(Clone, Debug, Serialize)]
pub struct AiInput {
    pub scan: ScanInfo,
    pub findings: Vec<FindingOut>,
    pub facts: Vec<FactOut>,
    pub timeline: Vec<TimelineOut>,
    pub not_checked: Vec<NotChecked>,
    pub user_description: String,
    pub offered_fixes: Vec<CatalogItem>,
    pub manual_steps: Vec<CatalogItem>,
}

/// Severity and the fixed sentence for a rule. The model gets the sentence, not any text from the PC.
fn finding_text(rule: &str) -> (&'static str, &'static str) {
    match rule {
        "crash.bugcheck" => ("warning", "Windows showed a blue screen (stop error) in the last 30 days."),
        "crash.power-loss" => ("warning", "The PC restarted at least twice with no crash record and no power-button press."),
        "crash.freeze" => ("warning", "The PC hung at least twice and was turned off with the power button."),
        "crash.no-evidence" => ("notice", "Crash dumps are off or could not be set up, so a crash would leave nothing to read."),
        "hw.whea-fatal" => ("warning", "Windows logged a fatal hardware error."),
        "hw.whea-corrected" => ("notice", "Windows corrected hardware errors three or more times in a week, after the first minute of startup."),
        "gpu.hang" => ("warning", "The graphics driver stopped responding three or more times in a week."),
        "gpu.tdr-override" => ("notice", "The graphics timeout setting (TDR) has been changed from Windows' default."),
        "gpu.throttle" => ("notice", "At the moment of the scan the NVIDIA graphics card reported a thermal slowdown or power brake."),
        "wifi.driver-drops" => ("warning", "Most Wi-Fi disconnects were reported by the adapter driver, and the adapter reset itself or the drops rose after a driver change."),
        "wifi.after-sleep" => ("warning", "Most Wi-Fi disconnects happened within two minutes after the PC woke up."),
        "wifi.power-saving" => ("notice", "Wi-Fi adapter power saving is on, and most disconnects happened right after waking."),
        "wifi.new-driver" => ("warning", "Wi-Fi disconnects became at least twice as frequent after the newest adapter driver was installed."),
        "net.upstream-down" => ("warning", "A probe to the router or the internet did not answer."),
        "svc.disabled" => ("notice", "A Windows service is set to Disabled."),
        "boot.nondefault" => ("notice", "A boot option that Windows does not use by default (test signing) is on."),
        "driver.verifier-on" => ("notice", "Driver Verifier is checking one or more drivers."),
        "game.anticheat" => ("notice", "Secure Boot is off or the TPM is missing or older than 2.0, which some online games' anti-cheat requires."),
        "disk.errors" => ("warning", "The drive reported three or more retries in a week."),
        "gpu.driver-old" => ("notice", "The installed graphics driver was built a year or more before the scan."),
        "saves.documents-onedrive" => ("notice", "The Documents folder is stored in OneDrive, where many games keep saves."),
        "memory.low-virtual" => ("notice", "Windows logged a low virtual memory condition in the last 30 days."),
        "memory.low-virtual-repeated" => ("warning", "Windows logged a low virtual memory condition three or more times in the last 30 days."),
        "defender.game-exclusions" => ("notice", "Windows Security has one or more game library folders on its exclusion list."),
        "battery.worn" => ("notice", "The battery's full charge is under 70% of its design capacity."),
        "disk.health" => ("warning", "A drive reports a Warning or Unhealthy status, uncorrected errors, or 90% or more of its rated endurance used."),
        "ram.speed-below-rated" => ("notice", "The memory runs at least a tenth slower than the speed its modules report."),
        "disk.system-low" => ("notice", "The Windows drive has less than 11 GB free, below what Microsoft says feature updates typically need."),
        "update.repeated-failure" => ("notice", "Windows logged three or more failed update installs in 14 days."),
        "boot.slower" => ("notice", "The last three Windows starts took at least half as long again, and 20 seconds more, than the earlier starts in the last 30 days."),
        "display.refresh-below-max" => ("notice", "A screen runs at a lower refresh rate than the highest one Windows lists for it at the same size."),
        "self.tweak-suspect" => ("notice", "The first failure came within 72 hours after a change PC-Opti made."),
        _ => ("notice", "A rule found something."),
    }
}

fn why_not_checked(state: Option<FactState>) -> &'static str {
    match state {
        None => "missing",
        Some(FactState::Denied) => "denied",
        Some(FactState::Timeout) => "timeout",
        Some(FactState::Unsupported) => "unsupported",
        Some(FactState::Error) => "error",
        Some(_) => "not_read",
    }
}

/// Whether a fact may be sent: it was read and is not local-only. One rule for facts, timeline and references.
/// A reference such as `wifi.disconnected@70` points at a record the model's copy no longer has.
fn record_in_payload(e: &str) -> bool {
    e.split_once('@').is_none_or(|(_, i)| i.split('-').next().and_then(|n| n.parse::<usize>().ok()).is_none_or(|n| n < MAX_AI_RECORDS))
}

fn sent(f: &Facts, id: &str) -> bool {
    f.get(id).is_some_and(|x| x.state.is_read() && x.privacy != Privacy::LocalOnly)
}

fn timeline(f: &Facts) -> Vec<TimelineOut> {
    // (fact id, kind, fixed text)
    let sources: [(&str, &'static str, &'static str); 5] = [
        ("journal.change", "change", "PC-Opti changed a setting"),
        ("wifi.driver_installed", "change", "Wi-Fi adapter driver installed"),
        ("crash.unclean_restart", "failure", "Unexpected restart"),
        ("crash.bugcheck", "failure", "Blue screen recorded"),
        ("hw.whea#18", "failure", "Fatal hardware error"),
    ];
    let mut rows: Vec<(Time, String, &'static str, &'static str, String)> = Vec::new();
    for (id, kind, what) in sources.into_iter().filter(|(id, _, _)| sent(f, id)) {
        // Only records the model's copy of the fact still has, so every timeline entry points at something it can see.
        for r in f.records(id, WINDOW_DAYS).into_iter().filter(|r| r.index < MAX_AI_RECORDS) {
            rows.push((r.at, fmt_time(r.at), kind, what, format!("{id}@{}", r.index)));
        }
    }
    // Older dev.driver_installed#* groups, if the collector writes them: any device's driver change.
    let mut dev: Vec<&str> = f.ids().filter(|i| i.starts_with("dev.driver_installed#") && sent(f, i)).copied().collect();
    dev.sort();
    for id in dev {
        for r in f.records(id, WINDOW_DAYS).into_iter().filter(|r| r.index < MAX_AI_RECORDS) {
            rows.push((r.at, fmt_time(r.at), "change", "Device driver installed", format!("{id}@{}", r.index)));
        }
    }
    rows.sort_by(|a, b| a.0.cmp(&b.0).then_with(|| a.4.cmp(&b.4)));
    rows.into_iter().enumerate().map(|(i, (_, time, kind, what, fact))| TimelineOut { id: format!("t{}", i + 1), time, kind, what, fact_ids: vec![fact] }).collect()
}

/// Seconds since 1970 back to the collector's layout.
pub fn fmt_time(t: Time) -> String {
    let days = t.div_euclid(86_400);
    let secs = t.rem_euclid(86_400);
    let z = days + 719_468;
    let era = z.div_euclid(146_097);
    let doe = z.rem_euclid(146_097);
    let yoe = (doe - doe / 1_460 + doe / 36_524 - doe / 146_096) / 365;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let d = doy - (153 * mp + 2) / 5 + 1;
    let m = if mp < 10 { mp + 3 } else { mp - 9 };
    let y = yoe + era * 400 + i64::from(m <= 2);
    format!("{y:04}-{m:02}-{d:02}T{:02}:{:02}:{:02}Z", secs / 3_600, secs % 3_600 / 60, secs % 60)
}

/// Builds the document. `None` when no fact could be read at all: there is nothing to analyse and the model
/// might fill the gap, so the call is not made.
pub fn build_input(file: &FactFile, report: &Report, now: Time, catalog: &Catalog, user_description: &str) -> Option<AiInput> {
    let f = Facts::new(file, now);
    if !file.facts.iter().any(|x| x.state == FactState::Ok) {
        return None;
    }
    let mut facts: Vec<FactOut> = file
        .facts
        .iter()
        .filter(|x| x.state.is_read() && x.privacy != Privacy::LocalOnly)
        .map(|x| FactOut { id: x.id.clone(), value: x.value.as_ref().map_or(Value::Null, |v| allowed_value(&x.id, v)), observed_at: x.observed_at.clone() })
        .collect();
    facts.sort_by(|a, b| a.id.cmp(&b.id));
    let mut log_oldest: Vec<(String, String)> = file
        .facts
        .iter()
        // Same rule as every other fact: read, and not local-only.
        .filter(|x| x.state == FactState::Ok && x.privacy != Privacy::LocalOnly)
        .filter_map(|x| {
            let v = x.value.as_ref()?.as_str()?;
            // Only a real timestamp: the field is free text in the file.
            super::fact::parse_time(v)?;
            Some((x.id.strip_prefix("log.oldest#")?.to_string(), v.to_string()))
        })
        .collect();
    log_oldest.sort();
    // A local-only fact's name is not sent either, whether or not it was read.
    let not_checked = report
        .not_checked
        .iter()
        .filter(|id| f.get(id).is_none_or(|x| x.privacy != Privacy::LocalOnly))
        .map(|id| NotChecked { id: id.clone(), why: why_not_checked(f.get(id).map(|x| x.state)) })
        .collect();
    let findings = report
        .findings
        .iter()
        .map(|x| {
            let (severity, text) = finding_text(x.rule);
            // Evidence that points at a fact that is not sent would name something the model cannot see.
            let evidence = x.evidence.iter().filter(|e| sent(&f, e.split('@').next().unwrap_or(e)) && record_in_payload(e)).cloned().collect();
            FindingOut { id: x.rule.to_string(), severity, text, evidence }
        })
        .collect();
    Some(AiInput {
        scan: ScanInfo { now: fmt_time(now), window_days: WINDOW_DAYS, log_oldest },
        findings,
        facts,
        timeline: timeline(&f),
        not_checked,
        user_description: user_description.chars().take(1_000).collect(),
        offered_fixes: catalog.offered_fixes.clone(),
        manual_steps: catalog.manual_steps.clone(),
    })
}

impl AiInput {
    /// The exact text sent as the user message, and shown in the preview.
    pub fn to_json(&self) -> String {
        serde_json::to_string_pretty(self).expect("the input has only strings, numbers and JSON values")
    }

    /// Every id an answer may cite as evidence: findings, facts, record references of sent event facts, and
    /// timeline entries.
    pub fn citable_ids(&self) -> HashSet<String> {
        let mut ids: HashSet<String> = self.findings.iter().map(|x| x.id.clone()).collect();
        ids.extend(self.timeline.iter().map(|x| x.id.clone()));
        for x in &self.facts {
            ids.insert(x.id.clone());
            let n = x.value.get("records").and_then(|r| r.as_array()).map_or(0, |r| r.len());
            ids.extend((0..n).map(|i| format!("{}@{i}", x.id)));
        }
        ids
    }

    pub fn fix_ids(&self) -> HashSet<&str> {
        self.offered_fixes.iter().map(|x| x.id.as_str()).collect()
    }

    pub fn step_ids(&self) -> HashSet<&str> {
        self.manual_steps.iter().map(|x| x.id.as_str()).collect()
    }
}

#[cfg(test)]
mod allowlist_tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn a_field_that_is_not_on_the_list_never_reaches_the_input() {
        let v = json!({"count": 1, "truncated": false, "secret": "x", "records": [{"at": "2026-12-22T10:00:00Z", "eventId": 8003, "extra": "y",
            "data": {"ReasonCode": "3", "SSID": "HomeNet-Louis", "InterfaceGuid": "{abc}", "UserName": "louis", "Unlisted": "z"}}]});
        let out = allowed_value("wifi.disconnected", &v);
        let text = out.to_string();
        for gone in ["secret", "extra", "SSID", "HomeNet-Louis", "InterfaceGuid", "UserName", "louis", "Unlisted"] {
            assert!(!text.contains(gone), "{gone} must be dropped: {text}");
        }
        assert_eq!(out["records"][0]["data"]["ReasonCode"], "3");
        assert_eq!(out["records"][0]["eventId"], 8003);
        assert_eq!(out["count"], 1);
    }

    #[test]
    fn a_kind_that_is_not_on_the_list_sends_its_structure_but_no_data() {
        let v = json!({"count": 1, "records": [{"at": "t", "eventId": 1, "data": {"Anything": "a", "Else": "b"}}]});
        assert_eq!(allowed_value("some.new.kind", &v)["records"][0]["data"], json!({}));
        // An object with no known keys sends nothing at all.
        assert_eq!(allowed_value("some.new.kind", &json!({"user": "x"})), json!({}));
    }

    #[test]
    fn a_group_with_many_records_sends_only_the_newest_and_says_it_was_cut() {
        let recs: Vec<Value> = (0..200).map(|i| json!({"at": format!("t{i}"), "eventId": 1, "data": {}})).collect();
        let out = allowed_value("wifi.disconnected", &json!({"count": 200, "truncated": false, "records": recs}));
        assert_eq!(out["records"].as_array().unwrap().len(), MAX_AI_RECORDS);
        assert_eq!(out["records"][0]["at"], "t0", "newest first is kept");
        assert_eq!(out["count"], 200);
        assert_eq!(out["truncated"], true);
        assert!(record_in_payload("wifi.disconnected@49") && !record_in_payload("wifi.disconnected@50") && record_in_payload("wifi.disconnected"));
    }

    #[test]
    fn long_text_is_cut_and_plain_values_pass() {
        let long = "a".repeat(500);
        assert_eq!(allowed_value("x", &json!(long)).as_str().unwrap().len(), MAX_TEXT);
        assert_eq!(allowed_value("x", &json!(5)), json!(5));
        assert_eq!(allowed_value("x", &json!(["a", 1, true, {"n": 1}])), json!(["a", 1, true, null]));
    }

    #[test]
    fn the_list_names_no_network_device_file_or_process_field() {
        let banned = ["SSID", "InterfaceGuid", "PrimaryDeviceName", "DumpFile", "Process", "Device", "Adapter", "UserName", "Computer"];
        for (kind, fields) in EVENT_FIELDS {
            for f in *fields {
                assert!(!banned.contains(f), "{kind} lists {f}");
            }
        }
    }
}
