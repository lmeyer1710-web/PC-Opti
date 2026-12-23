//! `scan::fixture_report`, the text behind the `scan_fixture` example that testers and CI run on one scan file.
use pcopti_core::scan::fixture_report;

fn fixture(name: &str) -> String {
    format!("{}/tests/fixtures/rules/{name}", env!("CARGO_MANIFEST_DIR"))
}

#[test]
fn prints_the_finding_with_its_severity_and_evidence() {
    let t = fixture_report(&fixture("crash.bugcheck/fires.json"), None, false).unwrap();
    assert!(t.contains("- crash.bugcheck [problem] Windows showed a blue screen"), "{t}");
    assert!(t.contains("evidence: crash.unclean_restart@0, crash.bugcheck@0"), "{t}");
    assert!(t.contains("Automatic fixes allowed: none") && t.contains("Not checked: nothing"), "{t}");
}

#[test]
fn a_near_miss_has_no_findings_and_json_is_valid() {
    assert!(fixture_report(&fixture("crash.bugcheck/near-miss.json"), None, false).unwrap().contains("No findings."));
    let v: serde_json::Value = serde_json::from_str(&fixture_report(&fixture("crash.bugcheck/fires.json"), None, true).unwrap()).unwrap();
    assert_eq!(v["findings"][0]["rule"], "crash.bugcheck");
}

#[test]
fn bad_input_is_an_error_that_says_why() {
    for (p, now) in [("/no/such/file.json".to_string(), None), (fixture("crash.bugcheck/fires.json"), Some("yesterday"))] {
        let e = fixture_report(&p, now, false).unwrap_err();
        assert!(e.len() > 10, "{e}");
    }
}
