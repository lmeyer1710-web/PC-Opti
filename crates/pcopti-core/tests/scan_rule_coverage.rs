//! Rule coverage over the tester's invented scans (tests/fixtures): which rules never fire on any of them, and which
//! rules fire on every healthy one.
//!
//! A rule that fires on every healthy PC is noise: it would flag every user, so it fails here. A rule no fixture
//! makes fire is listed (run with `cargo test --test scan_rule_coverage -- --nocapture`) so a fixture can be added; it
//! does not fail, because a new rule is often added before its fixture.
use pcopti_core::scan::{evaluate, parse_time, Fact, FactFile};
use std::collections::BTreeSet;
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

/// Every rule id: a quoted `a.b` or `a.b-c` string in rules.rs that is also an arm of the rule-text table in view.rs.
/// Fact ids with the same shape (such as `boot.time`) are not in that table.
fn all_rules() -> BTreeSet<String> {
    let root = Path::new(env!("CARGO_MANIFEST_DIR")).join("src/scan");
    let rules = std::fs::read_to_string(root.join("rules.rs")).unwrap();
    let view = std::fs::read_to_string(root.join("view.rs")).unwrap();
    // Only the rule-text table: the fact-label table below it also has `"disk.event#153" =>` style arms.
    let start = view.find("fn rule_text(").expect("rule_text in view.rs");
    let end = start + view[start..].find("\nfn label(").expect("label after rule_text");
    let view = &view[start..end];
    let mut out = BTreeSet::new();
    for (i, part) in rules.split('"').enumerate() {
        let is_id = i % 2 == 1 && part.contains('.') && part.chars().all(|c| c.is_ascii_lowercase() || c == '.' || c == '-');
        if is_id && view.contains(&format!("\"{part}\" =>")) {
            out.insert(part.to_string());
        }
    }
    out
}

/// The rules that fire on one fixture, with the same setup `scan_fixtures.rs` uses.
fn fired(p: &Path) -> BTreeSet<String> {
    let mut file: FactFile = serde_json::from_str(&std::fs::read_to_string(p).unwrap()).unwrap();
    let exp: serde_json::Value = serde_json::from_str(&std::fs::read_to_string(p.with_extension("expect.json")).unwrap()).unwrap();
    let now_text = exp["now"].as_str().unwrap().to_string();
    for (id, v) in [("sys.domain_joined", serde_json::json!(false)), ("sys.mdm_enrollments", serde_json::json!(0))] {
        if !file.facts.iter().any(|f| f.id == id) {
            file.facts.push(serde_json::from_value::<Fact>(serde_json::json!({"id": id, "value": v, "state": "ok", "readAt": now_text})).unwrap());
        }
    }
    for f in file.facts.iter_mut() {
        if f.read_at.is_none() {
            f.read_at = Some(now_text.clone());
        }
    }
    evaluate(&file, parse_time(&now_text).unwrap()).findings.iter().map(|f| f.rule.to_string()).collect()
}

#[test]
fn no_rule_fires_on_every_healthy_fixture_and_the_silent_ones_are_listed() {
    let root = Path::new(env!("CARGO_MANIFEST_DIR")).join("tests/fixtures");
    let mut all = vec![];
    files(&root.join("pcs"), &mut all);
    files(&root.join("rules"), &mut all);
    all.sort();
    assert!(all.len() > 30, "fixtures missing");

    let rules = all_rules();
    assert!(rules.len() >= 20, "found only {} rule ids; the way rules are listed has changed", rules.len());

    let mut ever: BTreeSet<String> = BTreeSet::new();
    let mut healthy: Vec<(String, BTreeSet<String>)> = vec![];
    for p in &all {
        let got = fired(p);
        ever.extend(got.iter().cloned());
        let name = p.file_name().unwrap().to_string_lossy().to_string();
        if name.starts_with("healthy") {
            healthy.push((name, got));
        }
    }
    assert!(healthy.len() >= 2, "need at least two healthy fixtures to tell noise from a finding");

    let never: Vec<&String> = rules.iter().filter(|r| !ever.contains(*r)).collect();
    eprintln!("rules no fixture makes fire ({} of {}): {never:?}", never.len(), rules.len());

    let noisy: Vec<&String> = rules.iter().filter(|r| healthy.iter().all(|(_, got)| got.contains(*r))).collect();
    assert!(noisy.is_empty(), "these rules fire on every healthy fixture ({}): {noisy:?}", healthy.len());
}
