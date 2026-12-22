//! No-admin matrix. For every fact in every fixture scan, pretend only that fact was refused ("denied", as when
//! Lathe is not run as administrator) and run all the rules. A refused fact must never be silently skipped and
//! never invent a finding: it must show up as "not checked", and the findings can only be the same or fewer.

use pcopti_core::scan::{evaluate, parse_time, FactFile};
use std::path::{Path, PathBuf};

fn files(dir: &Path, out: &mut Vec<PathBuf>) {
    for e in std::fs::read_dir(dir).unwrap() {
        let p = e.unwrap().path();
        if p.is_dir() {
            files(&p, out);
        } else if p.extension().is_some_and(|x| x == "json") {
            let n = p.file_name().unwrap().to_string_lossy().to_string();
            if !n.ends_with(".expect.json") && !n.ends_with(".ai.json") {
                out.push(p);
            }
        }
    }
}

fn load(p: &Path) -> (serde_json::Value, String) {
    let now = serde_json::from_str::<serde_json::Value>(&std::fs::read_to_string(p.with_extension("expect.json")).unwrap()).unwrap()["now"].as_str().unwrap().to_string();
    (serde_json::from_str(&std::fs::read_to_string(p).unwrap()).unwrap(), now)
}

fn run(v: &serde_json::Value, now: &str) -> pcopti_core::scan::Report {
    let mut file: FactFile = serde_json::from_value(v.clone()).unwrap();
    for f in file.facts.iter_mut() {
        if f.read_at.is_none() {
            f.read_at = Some(now.to_string());
        }
    }
    evaluate(&file, parse_time(now).unwrap())
}

#[test]
fn a_refused_fact_is_not_checked_and_never_creates_a_finding() {
    let root = Path::new(env!("CARGO_MANIFEST_DIR")).join("tests/fixtures");
    let mut all = vec![];
    files(&root.join("pcs"), &mut all);
    files(&root.join("rules"), &mut all);
    let mut checked = 0;
    let mut bad = vec![];
    for p in &all {
        let (base, now) = load(p);
        let before = run(&base, &now);
        let base_rules: Vec<String> = before.findings.iter().map(|f| f.rule.to_string()).collect();
        let n = base["facts"].as_array().unwrap().len();
        for i in 0..n {
            let state = base["facts"][i]["state"].as_str().unwrap_or("");
            if state != "ok" {
                continue;
            }
            let id = base["facts"][i]["id"].as_str().unwrap().to_string();
            let mut v = base.clone();
            v["facts"][i]["state"] = serde_json::json!("denied");
            v["facts"][i]["value"] = serde_json::Value::Null;
            if v["facts"][i].get("records").is_some() {
                v["facts"][i]["records"] = serde_json::json!([]);
            }
            let after = run(&v, &now);
            checked += 1;
            let name = p.file_name().unwrap().to_string_lossy();
            if !after.not_checked.contains(&id) {
                bad.push(format!("{name}: refusing {id} did not show up as not checked"));
            }
            for f in &after.findings {
                if !base_rules.contains(&f.rule.to_string()) {
                    bad.push(format!("{name}: refusing {id} created the finding {}", f.rule));
                }
            }
            // Nothing may be applied automatically on the strength of a fact that could not be read.
            for fix in &after.automatic_fixes {
                if !before.automatic_fixes.contains(fix) {
                    bad.push(format!("{name}: refusing {id} added the automatic fix {fix}"));
                }
            }
        }
    }
    assert!(checked > 500, "the matrix is too small: {checked}");
    assert!(bad.is_empty(), "{} problems, first ones:\n{}", bad.len(), bad.iter().take(15).cloned().collect::<Vec<_>>().join("\n"));
}

#[test]
fn a_scan_where_everything_was_refused_finds_nothing_and_fixes_nothing() {
    let p = Path::new(env!("CARGO_MANIFEST_DIR")).join("tests/fixtures/pcs/all-denied.json");
    let (v, now) = load(&p);
    let r = run(&v, &now);
    assert!(r.findings.is_empty() && r.automatic_fixes.is_empty());
    assert!(r.not_checked.len() >= v["facts"].as_array().unwrap().len());
}
