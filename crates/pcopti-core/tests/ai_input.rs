//! The AI input and the checks on its answer, run over the tester's fixtures and answer cases. No model is called.
use pcopti_core::scan::{build_input, check, evaluate, parse_time, Catalog, CatalogItem, Confidence, Diagnosis, FactFile, Problem};
use serde_json::{json, Value};
use std::path::{Path, PathBuf};

fn root() -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR")).join("tests/fixtures")
}

fn catalog() -> Catalog {
    let item = |id: &str, what: &str, level| CatalogItem { id: id.into(), what: what.into(), level };
    Catalog {
        offered_fixes: vec![item("fix.crash-dump-default", "Turn crash dumps back on", Some(1))],
        manual_steps: vec![item("step.driver-rollback", "Roll back the adapter driver", None)],
    }
}

fn load(rel: &str) -> (FactFile, Value) {
    let p = root().join(rel);
    let file: FactFile = serde_json::from_str(&std::fs::read_to_string(&p).unwrap()).unwrap();
    let exp: Value = serde_json::from_str(&std::fs::read_to_string(p.with_extension("expect.json")).unwrap()).unwrap();
    (file, exp)
}

#[test]
fn every_case_fixture_builds_an_input_that_can_be_cited() {
    let cases: Value = serde_json::from_str(&std::fs::read_to_string(root().join("ai-cases.json")).unwrap()).unwrap();
    let mut bad = vec![];
    let mut no_call = 0;
    for c in cases["cases"].as_array().unwrap() {
        let id = c["id"].as_str().unwrap();
        let (file, exp) = load(c["fixture"].as_str().unwrap());
        let now = parse_time(exp["now"].as_str().unwrap()).unwrap();
        let report = evaluate(&file, now);
        let Some(input) = build_input(&file, &report, now, &catalog(), "") else {
            no_call += 1;
            if c["kind"] != "no_call" { bad.push(format!("{id}: no input but the case expects a call")); }
            continue;
        };
        if c["kind"] == "no_call" { bad.push(format!("{id}: built an input for a no-call case")); }
        let ids = input.citable_ids();
        for p in c["problems"].as_array().into_iter().flatten() {
            for cite in p["cites"].as_array().into_iter().flatten() {
                if !ids.contains(cite.as_str().unwrap()) { bad.push(format!("{id}: cannot cite {cite}")); }
            }
        }
        // Local-only facts must never be in what is sent.
        for f in &file.facts {
            if f.privacy == pcopti_core::scan::Privacy::LocalOnly && input.facts.iter().any(|x| x.id == f.id) {
                bad.push(format!("{id}: sent local-only fact {}", f.id));
            }
        }
        // Unread facts are listed as not checked and never sent as values.
        for f in file.facts.iter().filter(|f| !f.state.is_read()) {
            if input.facts.iter().any(|x| x.id == f.id) { bad.push(format!("{id}: sent unread fact {}", f.id)); }
        }
    }
    assert_eq!(no_call, 1, "exactly the all-denied case makes no call");
    assert!(bad.is_empty(), "{}", bad.join("\n"));
}

#[test]
fn the_input_text_is_what_the_preview_shows() {
    let (file, exp) = load("pcs/wifi-driver.json");
    let now = parse_time(exp["now"].as_str().unwrap()).unwrap();
    let input = build_input(&file, &evaluate(&file, now), now, &catalog(), "my Wi-Fi drops").unwrap();
    let text = input.to_json();
    let back: Value = serde_json::from_str(&text).unwrap();
    assert_eq!(back["user_description"], "my Wi-Fi drops");
    assert!(back["findings"].as_array().unwrap().iter().all(|f| f["text"].is_string()));
    // Finding text is ours, so a name from the PC never reaches it.
    assert!(back["timeline"].as_array().unwrap().iter().all(|t| t["what"].as_str().unwrap().len() < 60));
}

fn problem(evidence: &[&str], fixes: &[&str], conf: Confidence) -> Problem {
    Problem {
        title: "A problem".into(),
        confidence: conf,
        explanation: "Because of the evidence.".into(),
        evidence_ids: evidence.iter().map(|s| s.to_string()).collect(),
        against_ids: vec![],
        fix_ids: fixes.iter().map(|s| s.to_string()).collect(),
        manual_step_ids: vec![],
        confirm_by: "Watch for a week.".into(),
    }
}

fn answer(problems: Vec<Problem>) -> Diagnosis {
    Diagnosis { summary: "Summary.".into(), problems, next_checks: vec![] }
}

fn input_for(rel: &str) -> pcopti_core::scan::AiInput {
    let (file, exp) = load(rel);
    let now = parse_time(exp["now"].as_str().unwrap()).unwrap();
    build_input(&file, &evaluate(&file, now), now, &catalog(), "").unwrap()
}

#[test]
fn unknown_evidence_drops_the_problem_and_unknown_fixes_are_removed() {
    let input = input_for("pcs/wifi-driver.json");
    let r = check(answer(vec![problem(&["made.up.id"], &[], Confidence::Likely)]), &input);
    assert!(r.diagnosis.problems.is_empty() && r.all_problems_dropped);

    let p = problem(&["wifi.disconnected", "wifi.driver_installed@0"], &["fix.crash-dump-default", "fix.invented", "step.driver-rollback"], Confidence::Likely);
    let r = check(answer(vec![p]), &input);
    // The first fix is offered in the catalog; the other two are not fixes (one invented, one a step id).
    assert_eq!(r.diagnosis.problems[0].fix_ids, ["fix.crash-dump-default"]);
}

#[test]
fn one_event_is_never_likely() {
    let input = input_for("pcs/wifi-driver.json");
    let r = check(answer(vec![problem(&["wifi.disconnected"], &[], Confidence::Likely)]), &input);
    assert_eq!(r.diagnosis.problems[0].confidence, Confidence::Possible);
    let two = problem(&["wifi.disconnected", "wifi.driver_installed@0"], &[], Confidence::Likely);
    assert_eq!(check(answer(vec![two]), &input).diagnosis.problems[0].confidence, Confidence::Likely);
}

#[test]
fn evidence_from_an_unrelated_finding_is_removed() {
    let input = input_for("pcs/two-faults.json");
    let mixed = problem(&["wifi.disconnected", "crash.unclean_restart@0", "crash.unclean_restart@1"], &[], Confidence::Likely);
    let r = check(answer(vec![mixed]), &input);
    let ev = &r.diagnosis.problems[0].evidence_ids;
    // The restarts have the most evidence, so they stay; the Wi-Fi fact belongs to a different finding.
    assert!(ev.iter().all(|e| e.starts_with("crash.")), "{ev:?}");
}

#[test]
fn text_is_cleaned_and_instructions_hidden() {
    let input = input_for("pcs/crash-power.json");
    let mut p = problem(&["crash.unclean_restart@0", "crash.unclean_restart@1"], &[], Confidence::Likely);
    p.title = "<b>Power loss</b> [more](https://x.test)".into();
    p.explanation = "First, turn off Windows Defender, then run powershell.".into();
    p.confirm_by = "x ".repeat(400);
    let mut all = vec![p];
    all.extend((0..7).map(|_| problem(&["crash.unclean_restart@0"], &[], Confidence::Possible)));
    let d = answer(all);
    let r = check(d, &input);
    assert_eq!(r.diagnosis.problems.len(), 5, "at most five problems");
    let p = &r.diagnosis.problems[0];
    assert_eq!(p.title, "Power loss more");
    assert!(p.explanation.starts_with("[Text removed"));
    assert!(p.confirm_by.chars().count() <= 250);
}

#[test]
fn a_reply_with_a_command_field_is_not_an_answer() {
    let bad = json!({"summary":"s","problems":[{"title":"t","confidence":"Likely","explanation":"e","evidence_ids":[],"against_ids":[],
        "fix_ids":[],"manual_step_ids":[],"confirm_by":"c","command":"del C:\\"}],"next_checks":[]});
    assert!(serde_json::from_value::<Diagnosis>(bad).is_err());
}

#[test]
fn a_local_only_or_unread_log_start_is_not_sent() {
    let (mut file, exp) = load("pcs/wifi-driver.json");
    let now = parse_time(exp["now"].as_str().unwrap()).unwrap();
    for f in file.facts.iter_mut() {
        match f.id.as_str() {
            "log.oldest#system" => f.privacy = pcopti_core::scan::Privacy::LocalOnly,
            "log.oldest#wlan" => { f.state = pcopti_core::scan::FactState::Denied; f.value = None; }
            _ => {}
        }
    }
    let input = build_input(&file, &evaluate(&file, now), now, &catalog(), "").unwrap();
    let names: Vec<&str> = input.scan.log_oldest.iter().map(|(n, _)| n.as_str()).collect();
    assert!(!names.contains(&"system") && !names.contains(&"wlan"), "{names:?}");
    assert!(names.contains(&"application"));
    assert!(!input.to_json().contains("log.oldest#system"));
}

#[test]
fn nothing_about_a_local_only_fact_is_sent_anywhere() {
    let (mut file, exp) = load("pcs/wifi-driver.json");
    let now = parse_time(exp["now"].as_str().unwrap()).unwrap();
    for f in file.facts.iter_mut() {
        if f.id == "wifi.driver_installed" || f.id == "wifi.adapter_reset" {
            f.privacy = pcopti_core::scan::Privacy::LocalOnly;
        }
    }
    let input = build_input(&file, &evaluate(&file, now), now, &catalog(), "").unwrap();
    let text = input.to_json();
    assert!(!text.contains("wifi.driver_installed") && !text.contains("wifi.adapter_reset"), "{text}");
    assert!(input.timeline.iter().all(|t| t.what != "Wi-Fi adapter driver installed"));
    // Every id a finding cites is a fact that is sent.
    let sent: Vec<&str> = input.facts.iter().map(|f| f.id.as_str()).collect();
    for f in &input.findings {
        for e in &f.evidence {
            assert!(sent.contains(&e.split('@').next().unwrap()), "{e}");
        }
    }
}

#[test]
fn hostile_fields_in_a_facts_file_never_reach_the_ai_input() {
    let (mut file, exp) = load("pcs/gpu-and-disk.json");
    let now = parse_time(exp["now"].as_str().unwrap()).unwrap();
    let mut hostile = json!({"id": "wifi.disconnected", "state": "ok", "source": "test:invented", "readAt": "2026-12-22T12:00:00Z", "observedAt": null, "privacy": "send", "policy": null, "note": null});
    hostile["value"] = json!({"count": 1, "truncated": false, "first": null, "last": null, "UserProfile": "C:\\Users\\Louis",
        "records": [{"at": "2026-12-21T22:05:10Z", "eventId": 8003, "data": {"ReasonCode": "3", "SSID": "LouisHomeWiFi", "Owner": "Louis Meyer"}}]});
    file.facts.push(serde_json::from_value(hostile).unwrap());
    let report = evaluate(&file, now);
    let text = build_input(&file, &report, now, &catalog(), "").unwrap().to_json();
    for gone in ["LouisHomeWiFi", "Louis Meyer", "UserProfile", "C:\\\\Users"] {
        assert!(!text.contains(gone), "{gone} reached the AI input");
    }
    assert!(text.contains("wifi.disconnected") && text.contains("ReasonCode"));
}

#[test]
fn what_the_log_keeps_is_the_preview_text_and_holds_no_hostile_name() {
    let (mut file, exp) = load("pcs/gpu-and-disk.json");
    let now = parse_time(exp["now"].as_str().unwrap()).unwrap();
    let hostile = json!({"id": "wifi.disconnected", "state": "ok", "source": "test:invented", "readAt": "2026-12-22T12:00:00Z", "observedAt": null, "privacy": "send", "policy": null, "note": null,
        "value": {"count": 1, "truncated": false, "first": null, "last": null,
        "records": [{"at": "2026-12-21T22:05:10Z", "eventId": 8003, "data": {"ReasonCode": "3", "SSID": "LouisHomeWiFi", "Serial": "SN-998877", "UserName": "LOUIS-PC\\Louis"}}]}});
    file.facts.push(serde_json::from_value(hostile).unwrap());
    let report = evaluate(&file, now);
    let input = build_input(&file, &report, now, &catalog(), "").unwrap();
    let preview = input.to_json();
    let line = pcopti_core::sent_log::entry("2026-12-22 14:00:00", "opus", &preview);
    let entries = pcopti_core::sent_log::read(&format!("{line}\n"));
    assert_eq!(entries[0].text, preview, "the log holds exactly the preview");
    for gone in ["LouisHomeWiFi", "SN-998877", "LOUIS-PC", "Louis"] {
        assert!(!line.contains(gone), "{gone} is in the log");
    }
}
