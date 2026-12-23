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
    for k in ["scannedAt", "findings", "opinions", "claude", "unchecked", "changes", "passed", "notEvaluated", "wifiDrops", "blueScreens", "outcomes", "sentText", "gameRunning"] {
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
    assert!(v["passed"].as_u64().unwrap() > 10, "rules really looked at these: {}", v["passed"]);
    assert_eq!(v["blueScreens"], 0);
}

#[test]
fn a_read_fact_that_no_rule_looks_at_is_never_counted_as_passed() {
    let p = Path::new(env!("CARGO_MANIFEST_DIR")).join("tests/fixtures/pcs/healthy-laptop.json");
    let exp: Value = serde_json::from_str(&std::fs::read_to_string(p.with_extension("expect.json")).unwrap()).unwrap();
    let now = parse_time(exp["now"].as_str().unwrap()).unwrap();
    let mut raw: Value = serde_json::from_str(&std::fs::read_to_string(&p).unwrap()).unwrap();
    let counts = |raw: &Value| {
        let file: FactFile = serde_json::from_value(raw.clone()).unwrap();
        let r = evaluate(&file, now);
        let v = serde_json::to_value(view(&file, &r, None, now, String::new())).unwrap();
        (v["passed"].as_u64().unwrap(), v["notEvaluated"].as_u64().unwrap(), r)
    };
    let (passed, not_eval, _) = counts(&raw);
    // Three more read facts that no rule has ever heard of.
    let template = raw["facts"].as_array().unwrap().iter().find(|f| f["state"] == "ok" || f["state"].is_string()).unwrap().clone();
    for n in 0..3 {
        let mut extra = template.clone();
        extra["id"] = format!("zz.no_rule_reads_this#{n}").into();
        raw["facts"].as_array_mut().unwrap().push(extra);
    }
    let (passed2, not_eval2, r) = counts(&raw);
    assert_eq!(passed2, passed, "facts without a rule must not raise the passed count");
    assert_eq!(not_eval2, not_eval + 3, "they are listed as collected, not evaluated");
    assert!(!r.evaluated.iter().any(|id| id.starts_with("zz.no_rule")));
    assert!(!r.evaluated.iter().any(|id| id == "sys.cpu.name"), "being required to exist is not being judged");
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

#[test]
fn a_finding_with_a_gated_fix_is_eligible_and_says_what_it_changes() {
    use serde_json::json;
    const NOW: &str = "2026-12-22T12:00:00Z";
    let ok = |id: &str, v: Value| json!({"id":id,"state":"ok","value":v,"readAt":NOW});
    let mk = |facts: Vec<Value>| -> Value {
        let f: FactFile = serde_json::from_value(json!({"format":"pcopti.facts","version":1,"facts":facts})).unwrap();
        let now = parse_time(NOW).unwrap();
        let r = evaluate(&f, now);
        serde_json::to_value(view(&f, &r, None, now, String::new())).unwrap()
    };
    let free = || vec![ok("sys.domain_joined", json!(false)), ok("sys.mdm_enrollments", json!(0))];
    // A disabled service Lathe may fix, plus one it may not.
    let mut facts = free();
    facts.push(ok("svc.start#Dhcp", json!(4)));
    facts.push(ok("svc.start#BITS", json!(4)));
    let v = mk(facts);
    let f = v["findings"].as_array().unwrap().iter().find(|f| f["id"] == "svc.disabled").unwrap();
    assert_eq!(f["handling"], "auto");
    let changes = f["changes"].as_array().unwrap();
    assert_eq!(changes.len(), 1, "only the fix that passed the gate: {changes:?}");
    assert_eq!((changes[0]["from"].as_str(), changes[0]["to"].as_str()), (Some("Disabled"), Some("Automatic")));
    assert_eq!(f["restart"], true);
    // On a managed PC nothing is eligible, so nothing is offered.
    let v = mk(vec![ok("sys.domain_joined", json!(true)), ok("sys.mdm_enrollments", json!(0)), ok("svc.start#Dhcp", json!(4))]);
    let f = v["findings"].as_array().unwrap().iter().find(|f| f["id"] == "svc.disabled").unwrap();
    assert_eq!((f["handling"].as_str(), f["changes"].as_array().unwrap().len()), (Some("none"), 0));
}

#[test]
fn a_collector_that_timed_out_or_was_skipped_leaves_its_facts_not_measured_with_that_reason() {
    let p = Path::new(env!("CARGO_MANIFEST_DIR")).join("tests/fixtures/pcs/healthy-laptop.json");
    let exp: Value = serde_json::from_str(&std::fs::read_to_string(p.with_extension("expect.json")).unwrap()).unwrap();
    let now = parse_time(exp["now"].as_str().unwrap()).unwrap();
    let mut raw: Value = serde_json::from_str(&std::fs::read_to_string(&p).unwrap()).unwrap();
    raw["facts"].as_array_mut().unwrap().retain(|f| f["id"] != "gpu.timeout" && f["id"] != "disk.event#153");
    raw["collectors"] = serde_json::json!([
        {"id": "crash.events", "state": "timeout", "ms": 45000, "note": null, "owns": ["gpu.timeout"]},
        {"id": "storage", "state": "skipped", "ms": 0, "note": "total time budget used up", "owns": ["disk.event#*"]}
    ]);
    let file: FactFile = serde_json::from_value(raw).unwrap();
    let r = evaluate(&file, now);
    let v = serde_json::to_value(view(&file, &r, None, now, String::new())).unwrap();
    let reasons: Vec<String> = v["unchecked"].as_array().unwrap().iter().map(|n| n["reason"].as_str().unwrap().to_string()).collect();
    assert!(reasons.iter().any(|x| x.contains("took too long") && x.contains("not measured")), "{reasons:?}");
    assert!(reasons.iter().any(|x| x.contains("time limit") && x.contains("not measured")), "{reasons:?}");
    assert!(v["findings"].as_array().unwrap().is_empty(), "missing facts never make a finding");
}

#[test]
fn a_scan_stopped_part_way_is_labelled_partial_offers_no_fix_and_says_why_facts_are_missing() {
    let p = Path::new(env!("CARGO_MANIFEST_DIR")).join("tests/fixtures/rules/crash.no-evidence/fires.json");
    let exp: Value = serde_json::from_str(&std::fs::read_to_string(p.with_extension("expect.json")).unwrap()).unwrap();
    let now = parse_time(exp["now"].as_str().unwrap()).unwrap();
    let mut raw: Value = serde_json::from_str(&std::fs::read_to_string(&p).unwrap()).unwrap();
    let build = |raw: &Value| {
        let file: FactFile = serde_json::from_value(raw.clone()).unwrap();
        let r = evaluate(&file, now);
        serde_json::to_value(view(&file, &r, None, now, String::new())).unwrap()
    };
    let whole = build(&raw);
    assert_eq!(whole["partial"], false);
    assert_eq!(whole["findings"][0]["handling"], "auto", "the whole scan offers the fix");
    raw["scan"]["partial"] = true.into();
    raw["facts"].as_array_mut().unwrap().retain(|f| f["id"] != "gpu.timeout");
    raw["collectors"] = serde_json::json!([{"id": "crash.events", "state": "cancelled", "ms": 0, "note": null, "owns": ["gpu.timeout"]}]);
    let part = build(&raw);
    assert_eq!(part["partial"], true);
    assert_eq!(part["findings"][0]["handling"], "none", "nothing is changed from a partial scan");
    assert!(part["findings"][0]["changes"].as_array().unwrap().is_empty());
    let reasons: Vec<&str> = part["unchecked"].as_array().unwrap().iter().map(|n| n["reason"].as_str().unwrap()).collect();
    assert!(reasons.iter().any(|r| r.contains("stopped the scan") && r.contains("not measured")), "{reasons:?}");
}

#[test]
fn every_finding_shows_its_work_with_the_rule_and_each_fact() {
    for rel in ["pcs/two-faults.json", "pcs/crash-bugcheck.json", "pcs/gpu-and-disk.json"] {
        let v = report(rel);
        let findings = v["findings"].as_array().unwrap();
        assert!(!findings.is_empty(), "{rel}");
        for f in findings {
            let w = &f["work"];
            assert_eq!(w["rule"], f["id"], "{rel}: the rule id is the finding's");
            assert_eq!(w["trigger"], f["line"], "{rel}");
            let facts = w["facts"].as_array().unwrap();
            assert!(!facts.is_empty(), "{rel}: {} cites nothing", f["id"]);
            for x in facts {
                for k in ["id", "label", "shows", "happened", "source", "readAt"] {
                    assert!(x.get(k).is_some(), "{rel}: work fact misses {k}");
                }
                let id = x["id"].as_str().unwrap();
                assert_eq!(!x["happened"].is_null(), id.contains('@'), "{rel}: {id}: only single events have a time");
            }
            let ids: Vec<&str> = facts.iter().map(|x| x["id"].as_str().unwrap()).collect();
            let mut unique = ids.clone();
            unique.sort();
            unique.dedup();
            assert_eq!(ids.len(), unique.len(), "{rel}: a fact is listed once");
        }
    }
}

#[test]
fn work_text_from_the_pc_is_cleaned_and_shortened() {
    let (mut raw, now) = {
        let p = Path::new(env!("CARGO_MANIFEST_DIR")).join("tests/fixtures/pcs/crash-bugcheck.json");
        let exp: Value = serde_json::from_str(&std::fs::read_to_string(p.with_extension("expect.json")).unwrap()).unwrap();
        (serde_json::from_str::<Value>(&std::fs::read_to_string(&p).unwrap()).unwrap(), parse_time(exp["now"].as_str().unwrap()).unwrap())
    };
    for f in raw["facts"].as_array_mut().unwrap() {
        f["source"] = format!("line one\nline two\u{7}{}", "x".repeat(500)).into();
    }
    let file: FactFile = serde_json::from_value(raw).unwrap();
    let r = evaluate(&file, now);
    let v = serde_json::to_value(view(&file, &r, None, now, String::new())).unwrap();
    let mut seen = 0;
    for f in v["findings"].as_array().unwrap() {
        for x in f["work"]["facts"].as_array().unwrap() {
            let s = x["source"].as_str().unwrap();
            assert!(s.chars().count() <= 80 && !s.chars().any(|c| c.is_control()), "{s:?}");
            seen += 1;
        }
    }
    assert!(seen > 0);
}
