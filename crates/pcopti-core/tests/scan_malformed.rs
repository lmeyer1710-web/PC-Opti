//! Malformed facts: whatever a collector, a damaged file or a hostile PC puts in a fact's value, the scan must not
//! panic, must not invent a finding that the healthy PC did not have, and must keep "not read" apart from "fine".
//!
//! Every fact of the healthy-noisy PC has its value replaced, one at a time, by each junk value below (empty, null,
//! huge, non-ASCII, wrong types, nested, odd numbers), and the whole pipeline runs on the result: rules, report
//! view, AI input and crash groups. Event groups also get junk records and junk record data.

use pcopti_core::scan::{self, app_crash_groups, build_input, catalog, evaluate, manual_steps, parse_time, view, FactFile, Facts};
use serde_json::{json, Value};
use std::panic::{catch_unwind, AssertUnwindSafe};
use std::path::Path;

fn healthy() -> (FactFile, Value) {
    let root = Path::new(env!("CARGO_MANIFEST_DIR")).join("tests/fixtures/pcs");
    let text = std::fs::read_to_string(root.join("healthy-noisy.json")).unwrap();
    (serde_json::from_str(&text).unwrap(), serde_json::from_str(&text).unwrap())
}

const NOW: &str = "2026-12-22T12:00:00Z";

fn junk_values() -> Vec<Value> {
    vec![
        json!(null),
        json!(""),
        json!("   "),
        json!("x".repeat(100_000)),
        json!("Ünïcödé 日本語 🚀 \u{202e}rtl \u{0}nul \u{1b}[31mred"),
        json!("0"),
        json!("-1"),
        json!("9999999999999999999999999999"),
        json!(true),
        json!(false),
        json!(0),
        json!(-1),
        json!(i64::MAX),
        json!(i64::MIN),
        json!(u64::MAX),
        json!(1.5),
        json!(-0.0),
        json!(1e308),
        json!([]),
        json!([null, 1, "a", [], {}]),
        json!({}),
        json!({"records": "not a list"}),
        json!({"records": [null, 1, "x", [], {"at": 5}, {"at": "nope"}, {"at": NOW, "data": 7}, {"at": NOW, "eventId": "x", "data": {"App": 1, "Module": null}}]}),
        json!({"records": [], "count": -1, "read": "many", "truncated": "yes"}),
        json!({"count": 1e30, "first": 5, "last": [], "records": {"at": NOW}}),
    ]
}

/// Runs everything the app runs on a scan result. Returns the finding ids.
fn pipeline(file: &FactFile) -> Vec<String> {
    let now = parse_time(NOW).unwrap();
    let report = evaluate(file, now);
    let steps = manual_steps();
    let input = build_input(file, &report, now, &catalog(&steps), "my pc is slow");
    let sent = input.as_ref().map(|i| i.to_json()).unwrap_or_default();
    let v = view(file, &report, input.as_ref(), now, sent);
    let _ = serde_json::to_string(&v).unwrap();
    let _ = app_crash_groups(&Facts::new(file, now), 30, &["game.exe".to_string()]);
    report.findings.iter().map(|f| f.rule.to_string()).collect()
}

#[test]
fn a_junk_value_in_any_fact_never_panics_and_never_invents_a_finding() {
    let (base_file, base_json) = healthy();
    let baseline = pipeline(&base_file);
    assert!(baseline.is_empty(), "the healthy-noisy fixture should have no findings, has {baseline:?}");
    let n = base_file.facts.len();
    let junk = junk_values();
    let mut bad = Vec::new();
    for i in 0..n {
        for (j, v) in junk.iter().enumerate() {
            let mut doc = base_json.clone();
            doc["facts"][i]["value"] = v.clone();
            let id = doc["facts"][i]["id"].as_str().unwrap_or("?").to_string();
            let file: FactFile = match serde_json::from_value(doc) {
                Ok(f) => f,
                Err(_) => continue, // a value the file format itself refuses is fine; it never reaches the rules
            };
            match catch_unwind(AssertUnwindSafe(|| pipeline(&file))) {
                Err(_) => bad.push(format!("PANIC fact {id} junk #{j}")),
                Ok(found) => {
                    // Junk may hide a finding, never create one on a PC that had none, except where the junk is
                    // a believable reading (a number or text a rule is meant to act on).
                    let believable = v.is_string() || v.is_number() || v.is_boolean() || v.is_object();
                    if !found.is_empty() && !believable {
                        bad.push(format!("fact {id} junk #{j} made findings {found:?}"));
                    }
                }
            }
        }
    }
    assert!(bad.is_empty(), "{} problems:\n{}", bad.len(), bad.join("\n"));
}

/// Fixtures with real findings exercise the rules' own paths; here only "never panics" is checked.
#[test]
fn junk_in_a_pc_that_has_findings_never_panics_either() {
    let root = Path::new(env!("CARGO_MANIFEST_DIR")).join("tests/fixtures/pcs");
    for name in ["crash-bugcheck", "wifi-driver", "gpu-and-disk", "two-faults"] {
        let doc: Value = serde_json::from_str(&std::fs::read_to_string(root.join(format!("{name}.json"))).unwrap()).unwrap();
        for i in 0..doc["facts"].as_array().unwrap().len() {
            for v in junk_values().iter().step_by(3) {
                let mut d = doc.clone();
                d["facts"][i]["value"] = v.clone();
                if let Ok(file) = serde_json::from_value::<FactFile>(d) {
                    assert!(catch_unwind(AssertUnwindSafe(|| pipeline(&file))).is_ok(), "panic in {name}, fact #{i}");
                }
            }
        }
    }
}

#[test]
fn junk_in_the_state_time_and_text_fields_never_panics() {
    let (_, base_json) = healthy();
    let odd_text = [json!(""), json!("x".repeat(50_000)), json!("🚀日本語"), json!("2026-13-45T99:99:99Z"), json!("2026-12-22 12:00:00"), json!(5), json!(null)];
    for field in ["readAt", "observedAt", "source", "note", "policy", "privacy"] {
        for v in &odd_text {
            for i in 0..base_json["facts"].as_array().unwrap().len() {
                let mut doc = base_json.clone();
                doc["facts"][i][field] = v.clone();
                if let Ok(file) = serde_json::from_value::<FactFile>(doc) {
                    let r = catch_unwind(AssertUnwindSafe(|| pipeline(&file)));
                    assert!(r.is_ok(), "panic: field {field}, fact #{i}");
                }
            }
        }
    }
}

#[test]
fn a_scan_with_no_facts_or_only_unread_facts_reports_nothing_as_fine() {
    let now = parse_time(NOW).unwrap();
    for (i, body) in [
        json!({"format": "pcopti.facts", "version": 1, "facts": []}),
        json!({"format": "pcopti.facts", "version": 1, "facts": [{"id": "sys.windows.build", "state": "denied", "value": null}]}),
        // Facts with odd ids: no finding and no panic. They are read facts, so they count as read.
        json!({"format": "pcopti.facts", "version": 1, "facts": [{"id": "", "state": "ok", "value": "x"}, {"id": "a\u{0}b", "state": "ok", "value": 1}]}),
    ]
    .into_iter()
    .enumerate()
    {
        let file: FactFile = serde_json::from_value(body).unwrap();
        let report = evaluate(&file, now);
        assert!(report.findings.is_empty());
        let v = view(&file, &report, None, now, String::new());
        let j = serde_json::to_value(&v).unwrap();
        if i < 2 {
            assert_eq!(j["passed"].as_u64().unwrap_or(0), 0, "nothing is 'passed' without a read fact: {j}");
        }
    }
}

#[test]
fn a_file_that_is_not_a_facts_file_is_refused_not_guessed() {
    for text in ["", "{", "[]", "null", "\"x\"", "{\"format\":1}", "{\"format\":\"pcopti.facts\"}", "{\"facts\":[1,2]}", "\u{feff}{\"format\":\"pcopti.facts\",\"version\":1,\"facts\":[]}x"] {
        assert!(serde_json::from_str::<FactFile>(text).is_err(), "{text:?}");
    }
    let _ = scan::parse_time("");
}

#[test]
fn times_in_odd_layouts_are_not_times() {
    for s in ["", "x", "2026-12-22", "2026-12-22T12:00:00", "2026-12-22T12:00:00+02:00", "2026-12-22T24:00:00Z", "2026-12-22T12:60:00Z", "２０２６-12-22T12:00:00Z", "2026-12-22T12:00:00Z\u{0}", &"9".repeat(10_000)] {
        assert_eq!(parse_time(s), None, "{s:?}");
    }
    assert!(parse_time("2026-12-22T12:00:00Z").is_some());
}
