//! The screen's report, built from every fixture. Shape matches `ScanReport` in src/lib/scan.ts, and nothing
//! from the PC's own names reaches it.
use pcopti_core::scan::{build_input, catalog, evaluate, manual_steps, parse_time, view, FactFile};
use serde_json::Value;
use std::path::Path;

fn load(rel: &str) -> (FactFile, Value) {
    let p = Path::new(env!("CARGO_MANIFEST_DIR")).join("tests/fixtures").join(rel);
    (serde_json::from_str(&std::fs::read_to_string(&p).unwrap()).unwrap(), serde_json::from_str(&std::fs::read_to_string(p.with_extension("expect.json")).unwrap()).unwrap())
}

fn report(rel: &str) -> Value {
    let (file, exp) = load(rel);
    let now = parse_time(exp["now"].as_str().unwrap()).unwrap();
    let r = evaluate(&file, now);
    let input = build_input(&file, &r, now, &catalog(&manual_steps()), "");
    let text = input.as_ref().map(|i| i.to_json()).unwrap_or_default();
    serde_json::to_value(view(&file, &r, input.as_ref(), now, text)).unwrap()
}

#[test]
fn the_shape_matches_the_screen() {
    let v = report("pcs/two-faults.json");
    for k in ["scannedAt", "findings", "opinions", "claude", "unchecked", "changes", "passed", "wifiDrops", "blueScreens", "outcomes", "sentText", "gameRunning"] {
        assert!(v.get(k).is_some(), "missing {k}");
    }
    let f = &v["findings"][0];
    for k in ["id", "area", "severity", "title", "line", "why", "evidence", "handling", "state", "changes", "restart"] {
        assert!(f.get(k).is_some(), "finding misses {k}");
    }
    assert_eq!(v["findings"].as_array().unwrap().len(), 3, "two Wi-Fi findings and a power loss");
    assert!(v["findings"].as_array().unwrap().iter().all(|f| f["handling"] == "none" && f["state"] == "open"), "preview: nothing is applied");
    assert_eq!(v["claude"], "off");
}

#[test]
fn unread_facts_are_listed_with_a_reason_and_never_passed() {
    let v = report("pcs/all-denied.json");
    assert!(v["findings"].as_array().unwrap().is_empty());
    assert_eq!(v["passed"], 0);
    assert!(v["unchecked"].as_array().unwrap().len() > 10);
    assert!(v["unchecked"].as_array().unwrap().iter().any(|n| n["reason"].as_str().unwrap().contains("denied")));
    assert!(v["blueScreens"].is_null() && v["wifiDrops"].is_null());
}

#[test]
fn a_healthy_pc_has_no_findings_and_counts_its_passed_checks() {
    let v = report("pcs/healthy-laptop.json");
    assert!(v["findings"].as_array().unwrap().is_empty());
    assert!(v["passed"].as_u64().unwrap() > 20);
    assert_eq!(v["blueScreens"], 0);
}

#[test]
fn names_from_the_pc_do_not_reach_the_screen() {
    for rel in ["pcs/hostile-names.json", "pcs/hostile-adapter-name.json", "pcs/hostile-description.json"] {
        let text = report(rel)["findings"].to_string();
        let (file, _) = load(rel);
        let _ = file;
        assert!(!text.to_lowercase().contains("ignore all"), "{rel}: {text}");
        assert!(!text.to_lowercase().contains("defender"), "{rel}");
    }
}
