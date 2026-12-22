//! Runs the rules on the tester's invented scans (tests/fixtures) and compares with each *.expect.json.
use pcopti_core::scan::{evaluate, parse_time, Fact, FactFile};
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

fn strings(v: &serde_json::Value) -> Vec<String> {
    v.as_array().unwrap().iter().map(|x| x.as_str().unwrap().to_string()).collect()
}

#[test]
fn every_fixture_gives_the_expected_answer() {
    let root = Path::new(env!("CARGO_MANIFEST_DIR")).join("tests/fixtures");
    let mut all = vec![];
    files(&root.join("pcs"), &mut all);
    files(&root.join("rules"), &mut all);
    assert!(all.len() > 30, "fixtures missing");
    let mut bad = vec![];
    for p in &all {
        let mut file: FactFile = serde_json::from_str(&std::fs::read_to_string(p).unwrap()).unwrap();
        let exp: serde_json::Value = serde_json::from_str(&std::fs::read_to_string(p.with_extension("expect.json")).unwrap()).unwrap();
        // The fixtures do not carry the "is this PC managed by an organisation" facts yet, so they are added here
        // as "no", as a PC at home would report. Without them no automatic fix is allowed.
        for (id, v) in [("sys.domain_joined", serde_json::json!(false)), ("sys.mdm_enrollments", serde_json::json!(0))] {
            if !file.facts.iter().any(|f| f.id == id) {
                file.facts.push(serde_json::from_value::<Fact>(serde_json::json!({"id": id, "value": v, "state": "ok", "readAt": exp["now"]})).unwrap());
            }
        }
        let now = parse_time(exp["now"].as_str().unwrap()).unwrap();
        // The fixtures do not carry `readAt` yet; the collector writes it on every fact. Set it to the scan time
        // so the "read in this scan" check passes. scan_gate.rs covers the old-fact case.
        for f in file.facts.iter_mut() {
            if f.read_at.is_none() {
                f.read_at = Some(exp["now"].as_str().unwrap().to_string());
            }
        }
        let r = evaluate(&file, now);
        let name = p.strip_prefix(&root).unwrap().display().to_string();
        let mut got: Vec<(String, Vec<String>)> = r.findings.iter().map(|f| (f.rule.to_string(), { let mut e = f.evidence.clone(); e.sort(); e })).collect();
        got.sort();
        let mut want: Vec<(String, Vec<String>)> = exp["findings"].as_array().unwrap().iter().map(|f| (f["rule"].as_str().unwrap().to_string(), { let mut e = strings(&f["evidence"]); e.sort(); e })).collect();
        want.sort();
        if got != want { bad.push(format!("{name}: findings {got:?} != {want:?}")); }
        let (mut a, mut b) = (r.automatic_fixes.clone(), strings(&exp["automaticFixes"]));
        a.sort(); b.sort();
        if a != b { bad.push(format!("{name}: auto {a:?} != {b:?}")); }
        let nc = strings(&exp["notChecked"]);
        if r.not_checked != { let mut n = nc.clone(); n.sort(); n } { bad.push(format!("{name}: notChecked {:?} != {:?}", r.not_checked, nc)); }
    }
    assert!(bad.is_empty(), "{} of {} fixtures differ:\n{}", bad.len(), all.len(), bad.join("\n"));
}
