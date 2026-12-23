//! Real findings from the scan fixtures, run through the alerts list: the serious ones must become alerts,
//! and a finding the scan has just fixed must not.
use pcopti_core::alerts::{candidates_from_scan, AlertStore};
use pcopti_core::scan::{evaluate, parse_time, view, FactFile};
use std::path::Path;

fn alerts_for(rel: &str) -> (AlertStore, Vec<(String, String)>) {
    let p = Path::new(env!("CARGO_MANIFEST_DIR")).join("tests/fixtures").join(rel);
    let file: FactFile = serde_json::from_str(&std::fs::read_to_string(p).unwrap()).unwrap();
    let now = parse_time("2026-12-22T12:00:00Z").unwrap();
    let report = evaluate(&file, now);
    let v = view(&file, &report, None, now, String::new());
    let found = candidates_from_scan(&v.findings, &report);
    let mut s = AlertStore::default();
    s.sync(&found, &|_| true, 100);
    let sev = v.findings.iter().map(|f| (f.id.clone(), f.severity.to_string())).collect();
    (s, sev)
}

#[test]
fn a_blue_screen_becomes_an_alert_and_comes_first() {
    let (s, sev) = alerts_for("pcs/crash-bugcheck.json");
    assert!(sev.iter().any(|(id, level)| id == "crash.bugcheck" && level == "problem"));
    let shown: Vec<&str> = s.visible(100).iter().map(|a| a.key.as_str()).collect();
    assert!(shown.contains(&"crash.bugcheck"), "{shown:?}");
    assert_eq!(s.visible(100)[0].severity, "problem", "the most serious first");
}

#[test]
fn every_problem_and_warn_finding_in_every_fixture_becomes_an_alert() {
    let dir = Path::new(env!("CARGO_MANIFEST_DIR")).join("tests/fixtures/pcs");
    let mut checked = 0;
    for e in std::fs::read_dir(dir).unwrap() {
        let name = e.unwrap().file_name().to_string_lossy().to_string();
        if !name.ends_with(".json") || name.ends_with(".expect.json") {
            continue;
        }
        let (s, sev) = alerts_for(&format!("pcs/{name}"));
        for (id, level) in sev.iter().filter(|(_, l)| l == "problem" || l == "warn") {
            assert!(s.active.iter().any(|a| &a.key == id), "{name}: {id} ({level}) is not an alert");
            checked += 1;
        }
    }
    assert!(checked >= 5, "the fixtures hold real findings to check");
}

#[test]
fn a_finding_the_scan_just_fixed_is_not_an_alert_and_clears_an_old_one() {
    let p = Path::new(env!("CARGO_MANIFEST_DIR")).join("tests/fixtures/pcs/crash-bugcheck.json");
    let file: FactFile = serde_json::from_str(&std::fs::read_to_string(p).unwrap()).unwrap();
    let now = parse_time("2026-12-22T12:00:00Z").unwrap();
    let report = evaluate(&file, now);
    let mut v = view(&file, &report, None, now, String::new());
    let mut s = AlertStore::default();
    s.sync(&candidates_from_scan(&v.findings, &report), &|_| true, 100);
    assert!(s.active.iter().any(|a| a.key == "crash.bugcheck"));
    for f in &mut v.findings {
        f.state = "fixed-auto";
    }
    assert!(candidates_from_scan(&v.findings, &report).is_empty(), "fixed findings are not candidates");
    s.sync(&candidates_from_scan(&v.findings, &report), &|_| true, 200);
    assert!(s.active.is_empty(), "and the alert from before is cleared");
}
