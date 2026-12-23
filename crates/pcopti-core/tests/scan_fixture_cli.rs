//! The `scan_fixture` example: runs the rules on one scan file for testers and CI.
use std::path::PathBuf;
use std::process::Command;

fn tool() -> PathBuf {
    // `cargo test` builds the examples next to the test binaries: target/<profile>/examples/scan_fixture.
    let mut p = std::env::current_exe().unwrap();
    p.pop();
    p.pop();
    p.push("examples");
    p.push(if cfg!(windows) { "scan_fixture.exe" } else { "scan_fixture" });
    assert!(p.exists(), "example not built: {}", p.display());
    p
}

fn fixture(name: &str) -> String {
    format!("{}/tests/fixtures/rules/{name}", env!("CARGO_MANIFEST_DIR"))
}

#[test]
fn prints_the_finding_with_its_severity_and_evidence() {
    let out = Command::new(tool()).arg(fixture("crash.bugcheck/fires.json")).output().unwrap();
    assert!(out.status.success());
    let t = String::from_utf8(out.stdout).unwrap();
    assert!(t.contains("- crash.bugcheck [problem] Windows showed a blue screen"), "{t}");
    assert!(t.contains("evidence: crash.unclean_restart@0, crash.bugcheck@0"), "{t}");
    assert!(t.contains("Automatic fixes allowed: none") && t.contains("Not checked: nothing"), "{t}");
}

#[test]
fn a_near_miss_has_no_findings_and_json_is_valid() {
    let out = Command::new(tool()).arg(fixture("crash.bugcheck/near-miss.json")).output().unwrap();
    assert!(String::from_utf8(out.stdout).unwrap().contains("No findings."));
    let out = Command::new(tool()).args([&fixture("crash.bugcheck/fires.json"), "--json"]).output().unwrap();
    let v: serde_json::Value = serde_json::from_slice(&out.stdout).unwrap();
    assert_eq!(v["findings"][0]["rule"], "crash.bugcheck");
}

#[test]
fn bad_input_exits_with_2_and_says_why() {
    for args in [vec!["/no/such/file.json"], vec![], vec!["x.json", "--wat"], vec![&fixture("crash.bugcheck/fires.json")[..], "--now", "yesterday"]] {
        let out = Command::new(tool()).args(&args).output().unwrap();
        assert_eq!(out.status.code(), Some(2), "{args:?}");
        assert!(!out.stderr.is_empty(), "{args:?}");
    }
}
