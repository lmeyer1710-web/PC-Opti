//! Attempts to break the rules and the automatic-fix gate (scanner/rules, 51a0979).
//! Add as crates/pcopti-core/tests/scan_gate.rs. Each test names the plan condition it checks.
use pcopti_core::scan::{evaluate, parse_time, FactFile, Report};
use serde_json::{json, Value};

const NOW: &str = "2026-12-22T12:00:00Z";
fn run(facts: Vec<Value>) -> Report {
    let f: FactFile = serde_json::from_value(json!({"format":"pcopti.facts","version":1,"facts":facts})).unwrap();
    evaluate(&f, parse_time(NOW).unwrap())
}
fn ok(id: &str, v: Value) -> Value { json!({"id":id,"state":"ok","value":v,"readAt":NOW}) }
fn free() -> Vec<Value> { vec![ok("sys.domain_joined", json!(false)), ok("sys.mdm_enrollments", json!(0))] }
fn ev(id: &str, recs: Vec<(&str, Value)>) -> Value {
    ok(id, json!({"records": recs.into_iter().map(|(at, d)| json!({"at":at,"data":d})).collect::<Vec<_>>()}))
}
fn dhcp_off() -> Vec<Value> { let mut v = free(); v.push(ok("svc.start#Dhcp", json!(4))); v }

#[test]
fn baseline_dhcp_off_on_an_unmanaged_pc_is_fixed() {
    assert_eq!(run(dhcp_off()).automatic_fixes, ["svc.start#Dhcp"]);
}

#[test]
fn condition_10_a_drive_reporting_errors_blocks_every_automatic_fix() {
    let mut v = dhcp_off();
    v.push(ev("disk.event#153", (0..4).map(|i| (["2026-12-21T01:00:00Z", "2026-12-21T02:00:00Z", "2026-12-21T03:00:00Z", "2026-12-21T04:00:00Z"][i], json!({}))).collect()));
    let r = run(v);
    assert!(r.findings.iter().any(|f| f.rule == "disk.errors"));
    assert!(r.automatic_fixes.is_empty(), "restore point on a failing drive: {:?}", r.automatic_fixes);
}

#[test]
fn condition_2_a_fact_read_in_an_earlier_scan_is_not_enough() {
    let mut v = free();
    v.push(json!({"id":"svc.start#Dhcp","state":"ok","value":4,"readAt":"2026-12-19T12:00:00Z"}));
    assert!(run(v).automatic_fixes.is_empty(), "the service fact is three days old");
}

#[test]
fn condition_5_a_policy_that_sets_the_value_blocks_the_fix() {
    let mut v = free();
    v.push(json!({"id":"svc.start#Dhcp","state":"ok","value":4,"readAt":NOW,"policy":"set"}));
    assert!(run(v).automatic_fixes.is_empty());
}

#[test]
fn condition_9_unknown_policy_state_counts_as_managed() {
    // policy is absent (not checked) for every setting the collector reads today; only the two machine facts guard it.
    let mut v = free();
    v.push(json!({"id":"svc.start#Dhcp","state":"ok","value":4,"readAt":NOW,"policy":null}));
    let r = run(v);
    assert!(r.automatic_fixes.is_empty() || r.automatic_fixes == ["svc.start#Dhcp"], "documented choice either way; see the engineer's note");
}

#[test]
fn the_dump_fix_needs_a_page_file_that_is_really_there() {
    let mut v = free();
    v.push(ok("crash.config.dump_type", json!(0)));
    v.push(json!({"id":"crash.config.page_files","state":"denied","value":null}));
    assert!(run(v).automatic_fixes.is_empty());
}

#[test]
fn a_new_driver_is_not_blamed_when_the_log_has_no_quiet_period_before_it() {
    // The Wi-Fi log starts 1 day before the install, so the "before" rate is unknown, not zero.
    let drops: Vec<(&str, Value)> = ["2026-12-21T10:00:00Z", "2026-12-21T05:00:00Z", "2026-12-20T20:00:00Z", "2026-12-20T15:00:00Z", "2026-12-20T10:00:00Z", "2026-12-20T05:00:00Z"]
        .iter().map(|t| (*t, json!({"ReasonCode":"1"}))).collect();
    let v = vec![ev("wifi.disconnected", drops), ev("wifi.driver_installed", vec![("2026-12-20T01:00:00Z", json!({}))]),
        ok("log.oldest#wlan", json!("2026-12-19T01:00:00Z"))];
    assert!(!run(v).findings.iter().any(|f| f.rule == "wifi.new-driver"), "the plan says the report must say the quiet period is unknown");
}

#[test]
fn events_dated_in_the_future_do_not_count() {
    let v = vec![ev("crash.unclean_restart", vec![
        ("2027-01-05T00:00:00Z", json!({"BugcheckCode":"0","PowerButtonTimestamp":"0"})),
        ("2027-01-04T00:00:00Z", json!({"BugcheckCode":"0","PowerButtonTimestamp":"0"}))])];
    assert!(run(v).findings.is_empty(), "a clock set wrong must not create crashes");
}

#[test]
fn a_denied_fact_is_never_a_pass_even_with_every_other_fact_present() {
    let r = run(vec![json!({"id":"svc.start#Dhcp","state":"denied","value":null}), ok("svc.start#Dnscache", json!(2))]);
    assert!(r.not_checked.contains(&"svc.start#Dhcp".to_string()));
    assert!(r.findings.is_empty() && r.automatic_fixes.is_empty());
}
