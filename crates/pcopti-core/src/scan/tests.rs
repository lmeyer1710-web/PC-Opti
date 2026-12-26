use super::*;
use serde_json::json;

const NOW: &str = "2026-12-22T12:00:00Z";

fn file(mut facts: serde_json::Value) -> FactFile {
    // Facts here count as read in this scan; the freshness check has its own tests in tests/scan_gate.rs.
    for f in facts.as_array_mut().unwrap() {
        f.as_object_mut().unwrap().entry("readAt").or_insert(json!(NOW));
    }
    serde_json::from_value(json!({"format":"pcopti.facts","version":1,"facts":facts})).unwrap()
}
fn run(f: &FactFile) -> Report {
    evaluate(f, parse_time(NOW).unwrap())
}
fn rules(r: &Report) -> Vec<&str> {
    r.findings.iter().map(|f| f.rule).collect()
}
fn k41(recs: serde_json::Value) -> serde_json::Value {
    json!({"id":"crash.unclean_restart","state":"ok","value":{"records":recs}})
}

#[test]
fn held_power_button_is_a_freeze_not_a_power_loss() {
    let f = file(json!([k41(json!([
        {"at":"2026-12-20T00:00:00Z","data":{"BugcheckCode":"0","PowerButtonTimestamp":"132"}},
        {"at":"2026-12-10T00:00:00Z","data":{"BugcheckCode":"0","PowerButtonTimestamp":"99"}}
    ]))]));
    assert_eq!(rules(&run(&f)), ["crash.freeze"]);
}

#[test]
fn dump_setup_failure_means_no_evidence() {
    let f = file(json!([{"id":"crash.dump_setup_failed","state":"ok","value":{"records":[{"at":"2026-12-21T00:00:00Z","data":{}}]}}]));
    assert_eq!(rules(&run(&f)), ["crash.no-evidence"]);
}

#[test]
fn unread_facts_never_make_a_finding_and_are_listed() {
    let f = file(json!([{"id":"svc.start#Dhcp","state":"denied","value":null}]));
    let r = run(&f);
    assert!(r.findings.is_empty());
    assert!(r.not_checked.contains(&"svc.start#Dhcp".to_string()));
}

#[test]
fn no_automatic_fix_unless_the_pc_is_known_to_be_unmanaged() {
    let svc = json!({"id":"svc.start#Dhcp","state":"ok","value":4});
    let free = [json!({"id":"sys.domain_joined","state":"ok","value":false}), json!({"id":"sys.mdm_enrollments","state":"ok","value":0})];
    assert!(run(&file(json!([svc]))).automatic_fixes.is_empty());
    let joined = json!([svc, {"id":"sys.domain_joined","state":"ok","value":true}, free[1]]);
    assert!(run(&file(joined)).automatic_fixes.is_empty());
    let unknown = json!([svc, {"id":"sys.domain_joined","state":"denied","value":null}, free[1]]);
    assert!(run(&file(unknown)).automatic_fixes.is_empty());
    assert_eq!(run(&file(json!([svc, free[0], free[1]]))).automatic_fixes, ["svc.start#Dhcp"]);
}

#[test]
fn other_disabled_services_are_asked_about_not_fixed() {
    let f = file(json!([{"id":"svc.start#WlanSvc","state":"ok","value":4},
        {"id":"sys.domain_joined","state":"ok","value":false},{"id":"sys.mdm_enrollments","state":"ok","value":0}]));
    let r = run(&f);
    assert_eq!(rules(&r), ["svc.disabled"]);
    assert!(r.automatic_fixes.is_empty());
}

#[test]
fn dumps_off_without_a_page_file_is_not_fixed_automatically() {
    let f = file(json!([{"id":"crash.config.dump_type","state":"ok","value":0},
        {"id":"sys.domain_joined","state":"ok","value":false},{"id":"sys.mdm_enrollments","state":"ok","value":0}]));
    let r = run(&f);
    assert_eq!(rules(&r), ["crash.no-evidence"]);
    assert!(r.automatic_fixes.is_empty());
}

fn probe(id: &str, value: serde_json::Value, state: &str) -> serde_json::Value {
    json!({"id":id,"state":state,"value":value,"privacy":"send","observedAt":"2026-12-22T11:30:00Z"})
}

#[test]
fn router_or_internet_not_answering_is_an_upstream_finding_with_only_the_failed_probes() {
    let both = run(&file(json!([probe("watch.router_ok", json!(false), "ok"), probe("watch.internet_ok", json!(false), "ok")])));
    assert_eq!(both.findings[0].rule, "net.upstream-down");
    assert_eq!(both.findings[0].evidence, ["watch.router_ok", "watch.internet_ok"]);
    let only_internet = run(&file(json!([probe("watch.router_ok", json!(true), "ok"), probe("watch.internet_ok", json!(false), "ok")])));
    assert_eq!(only_internet.findings[0].evidence, ["watch.internet_ok"]);
}

#[test]
fn answering_probes_or_unread_probes_say_nothing() {
    let ok = run(&file(json!([probe("watch.router_ok", json!(true), "ok"), probe("watch.internet_ok", json!(true), "ok")])));
    assert!(!rules(&ok).contains(&"net.upstream-down"));
    // A probe that could not be read is not "down".
    let unread = run(&file(json!([probe("watch.router_ok", json!(null), "error"), probe("watch.internet_ok", json!(false), "timeout")])));
    assert!(!rules(&unread).contains(&"net.upstream-down"));
    assert!(!rules(&run(&file(json!([])))).contains(&"net.upstream-down"));
}

#[test]
fn an_upstream_finding_never_allows_an_automatic_fix() {
    let r = run(&file(json!([probe("watch.router_ok", json!(false), "ok")])));
    assert!(r.automatic_fixes.is_empty());
}

#[test]
fn old_undated_or_stale_probes_say_nothing() {
    let with = |extra: serde_json::Value| {
        let mut p = probe("watch.router_ok", json!(false), "ok");
        p.as_object_mut().unwrap().extend(extra.as_object().unwrap().clone());
        run(&file(json!([p])))
    };
    // observed 12 weeks ago, never dated, dated in the future, or read long before this scan
    assert!(with(json!({"observedAt":"2026-09-29T12:00:00Z"})).findings.is_empty());
    assert!(with(json!({"observedAt":null})).findings.is_empty());
    assert!(with(json!({"observedAt":"2026-12-23T12:00:00Z"})).findings.is_empty());
    assert!(with(json!({"readAt":"2026-12-22T09:00:00Z"})).findings.is_empty());
    assert_eq!(with(json!({})).findings.len(), 1);
}

// ---- anti-cheat readiness ----

#[test]
fn secure_boot_off_is_reported_for_anticheat() {
    let f = file(json!([{"id":"sys.secure_boot","state":"ok","value":0}]));
    let r = run(&f);
    assert_eq!(rules(&r), ["game.anticheat"]);
    assert_eq!(r.findings[0].evidence, ["sys.secure_boot"]);
    assert!(r.automatic_fixes.is_empty(), "BIOS settings are never changed by the app");
}

#[test]
fn secure_boot_on_and_a_tpm_2_is_quiet() {
    let f = file(json!([
        {"id":"sys.secure_boot","state":"ok","value":1},
        {"id":"sys.tpm.present","state":"ok","value":true},
        {"id":"sys.tpm.version","state":"ok","value":"2.0"}
    ]));
    assert!(run(&f).findings.is_empty());
}

#[test]
fn a_missing_tpm_or_an_old_one_is_reported() {
    let none = file(json!([{"id":"sys.tpm.present","state":"ok","value":false}]));
    assert_eq!(run(&none).findings[0].evidence, ["sys.tpm.present"]);
    let old = file(json!([{"id":"sys.tpm.present","state":"ok","value":true},{"id":"sys.tpm.version","state":"ok","value":"1.2"}]));
    assert_eq!(run(&old).findings[0].evidence, ["sys.tpm.version"]);
}

#[test]
fn unread_anticheat_facts_are_not_checked_not_passed() {
    // No admin rights: the TPM query is denied. Secure Boot not set means a BIOS-mode PC; neither is "off".
    let f = file(json!([
        {"id":"sys.secure_boot","state":"not_set","value":null},
        {"id":"sys.tpm.present","state":"denied","value":null}
    ]));
    let r = run(&f);
    assert!(r.findings.is_empty());
    assert!(r.not_checked.contains(&"sys.tpm.present".to_string()));
}

#[test]
fn all_three_gaps_make_one_finding_with_all_evidence() {
    let f = file(json!([
        {"id":"sys.secure_boot","state":"ok","value":0},
        {"id":"sys.tpm.present","state":"ok","value":true},
        {"id":"sys.tpm.version","state":"ok","value":"1.2"}
    ]));
    let r = run(&f);
    assert_eq!(r.findings.len(), 1);
    assert_eq!(r.findings[0].evidence, ["sys.secure_boot", "sys.tpm.version"]);
}

fn throttle(id: &str, reasons: serde_json::Value) -> serde_json::Value {
    json!({"id":id,"state":"ok","value":reasons,"privacy":"send","readAt":NOW})
}

#[test]
fn a_thermal_slowdown_or_power_brake_in_the_snapshot_is_a_finding() {
    for reason in ["thermal_hw", "thermal_sw", "power_brake"] {
        let r = run(&file(json!([throttle("gpu.throttle#nvidia-1", json!(["power_cap", reason]))])));
        assert_eq!(rules(&r), ["gpu.throttle"], "{reason}");
        assert_eq!(r.findings[0].evidence, ["gpu.throttle#nvidia-1"]);
        assert!(r.automatic_fixes.is_empty());
    }
}

#[test]
fn a_power_cap_alone_or_idle_clocks_are_normal_and_say_nothing() {
    for reasons in [json!(["power_cap"]), json!(["idle"]), json!(["hw_slowdown"]), json!([]), json!(["power_cap", "idle", "app_clocks"])] {
        assert!(run(&file(json!([throttle("gpu.throttle#nvidia-1", reasons.clone())]))).findings.is_empty(), "{reasons}");
    }
}

#[test]
fn an_unread_or_stale_throttle_reading_says_nothing_and_is_not_checked() {
    let unread = json!({"id":"gpu.throttle#nvidia-1","state":"unsupported","value":null,"note":"no_nvidia_smi"});
    let r = run(&file(json!([unread])));
    assert!(r.findings.is_empty());
    assert!(r.not_checked.contains(&"gpu.throttle#nvidia-1".to_string()));
    let mut stale = throttle("gpu.throttle#nvidia-1", json!(["thermal_hw"]));
    stale["readAt"] = json!("2026-12-22T09:00:00Z");
    assert!(run(&file(json!([stale]))).findings.is_empty());
}

#[test]
fn the_second_card_counts_too_and_only_throttled_cards_are_cited() {
    let r = run(&file(json!([throttle("gpu.throttle#nvidia-1", json!(["power_cap"])), throttle("gpu.throttle#nvidia-2", json!(["thermal_sw"]))])));
    assert_eq!(r.findings[0].evidence, ["gpu.throttle#nvidia-2"]);
}

// ---- slower startups ----

/// Startup records: (days ago, BootTime in milliseconds).
fn boots(list: &[(i64, i64)]) -> serde_json::Value {
    let recs: Vec<serde_json::Value> = list
        .iter()
        .map(|(d, ms)| {
            let at = fmt_time(parse_time(NOW).unwrap() - d * 86_400);
            json!({"at": at, "data": {"BootTime": ms.to_string()}})
        })
        .collect();
    json!({"id":"boot.time","state":"ok","value":{"records":recs}})
}

#[test]
fn three_slow_starts_after_steady_ones_are_reported() {
    let f = file(json!([boots(&[(1, 90_000), (3, 95_000), (5, 88_000), (8, 40_000), (12, 42_000), (16, 39_000), (20, 41_000)])]));
    let r = run(&f);
    assert_eq!(rules(&r), ["boot.slower"]);
    assert_eq!(r.findings[0].evidence, ["boot.time"]);
}

#[test]
fn steady_or_slightly_slower_starts_are_quiet() {
    let steady = file(json!([boots(&[(1, 41_000), (3, 40_000), (5, 42_000), (8, 40_000), (12, 41_000), (16, 39_000)])]));
    assert!(run(&steady).findings.is_empty());
    // 1.4 times slower and 12 seconds more: not enough on either test.
    let mild = file(json!([boots(&[(1, 56_000), (3, 57_000), (5, 55_000), (8, 40_000), (12, 41_000), (16, 39_000)])]));
    assert!(run(&mild).findings.is_empty());
    // Doubled, but only 10 seconds more: a fast PC getting a little slower is not news.
    let small = file(json!([boots(&[(1, 20_000), (3, 21_000), (5, 19_000), (8, 10_000), (12, 11_000), (16, 9_000)])]));
    assert!(run(&small).findings.is_empty());
}

#[test]
fn too_few_starts_or_one_odd_start_say_nothing() {
    let few = file(json!([boots(&[(1, 90_000), (3, 95_000), (5, 88_000), (8, 40_000), (12, 42_000)])]));
    assert!(run(&few).findings.is_empty());
    // One slow start among fast ones: the median of the newest three stays low.
    let one = file(json!([boots(&[(1, 120_000), (3, 40_000), (5, 41_000), (8, 40_000), (12, 42_000), (16, 39_000)])]));
    assert!(run(&one).findings.is_empty());
}

#[test]
fn starts_outside_the_window_and_unreadable_times_are_ignored() {
    let old = file(json!([boots(&[(1, 90_000), (3, 95_000), (5, 88_000), (40, 40_000), (45, 42_000), (50, 39_000)])]));
    assert!(run(&old).findings.is_empty(), "the quiet period before is not in the 30-day window");
    let denied = file(json!([{"id":"boot.time","state":"denied","value":null}]));
    let r = run(&denied);
    assert!(r.findings.is_empty());
    assert!(r.not_checked.contains(&"boot.time".to_string()));
}

#[test]
fn startup_records_in_any_order_give_the_same_answer() {
    let newest_first = [(1, 90_000), (3, 95_000), (5, 88_000), (8, 40_000), (12, 42_000), (16, 39_000)];
    let mut oldest_first = newest_first;
    oldest_first.reverse();
    assert_eq!(rules(&run(&file(json!([boots(&newest_first)])))), ["boot.slower"]);
    assert_eq!(rules(&run(&file(json!([boots(&oldest_first)])))), ["boot.slower"], "oldest first must not compare the wrong starts");
}

// ---- drive health ----

fn disk_facts(n: u32, health: &str, wear: Option<i64>, errors: Option<i64>) -> Vec<serde_json::Value> {
    let opt = |id: String, v: Option<i64>| match v {
        Some(x) => json!({"id":id,"state":"ok","value":x}),
        None => json!({"id":id,"state":"not_set","value":null}),
    };
    vec![
        json!({"id":format!("disk.health#disk-{n}"),"state":"ok","value":health}),
        opt(format!("disk.wear#disk-{n}"), wear),
        opt(format!("disk.media_errors#disk-{n}"), errors),
    ]
}

#[test]
fn a_healthy_drive_with_little_wear_is_quiet() {
    let f = file(json!(disk_facts(1, "Healthy", Some(12), Some(0))));
    assert!(run(&f).findings.is_empty());
}

#[test]
fn a_drive_that_reports_warning_or_unhealthy_is_a_finding() {
    for h in ["Warning", "Unhealthy"] {
        let r = run(&file(json!(disk_facts(1, h, Some(5), Some(0)))));
        assert_eq!(rules(&r), ["disk.health"], "{h}");
        assert_eq!(r.findings[0].evidence, ["disk.health#disk-1"]);
    }
}

#[test]
fn media_errors_or_worn_out_drives_are_findings_with_their_own_evidence() {
    let r = run(&file(json!(disk_facts(2, "Healthy", Some(95), Some(3)))));
    assert_eq!(rules(&r), ["disk.health"]);
    assert_eq!(r.findings[0].evidence, ["disk.media_errors#disk-2", "disk.wear#disk-2"]);
    assert!(run(&file(json!(disk_facts(1, "Healthy", Some(89), Some(0))))).findings.is_empty());
}

fn limited(days_ago: &[i64]) -> serde_json::Value {
    let recs: Vec<serde_json::Value> = days_ago.iter().map(|d| json!({"at": fmt_time(parse_time(NOW).unwrap() - d * 86_400), "data": {}})).collect();
    json!({"id":"cpu.firmware_limited","state":"ok","value":{"records":recs}})
}

#[test]
fn a_processor_limited_by_firmware_shows_only_when_repeated() {
    assert!(run(&file(json!([limited(&[1, 2])]))).findings.is_empty(), "two in a week is not repeated");
    assert!(run(&file(json!([limited(&[1, 9, 20])]))).findings.is_empty(), "three, but not within 7 days");
    let r = run(&file(json!([limited(&[0, 3, 6])])));
    assert_eq!(rules(&r), ["cpu.firmware-limited"]);
    assert_eq!(r.findings[0].evidence, ["cpu.firmware_limited"]);
}

fn latency_fact(n: u32, ms: Option<i64>) -> serde_json::Value {
    match ms {
        Some(x) => json!({"id":format!("disk.latency_max_ms#disk-{n}"),"state":"ok","value":x}),
        None => json!({"id":format!("disk.latency_max_ms#disk-{n}"),"state":"not_set","value":null}),
    }
}

#[test]
fn a_single_request_over_ten_seconds_is_a_finding_and_ten_seconds_is_not() {
    let mut facts = disk_facts(1, "Healthy", Some(10), Some(0));
    facts.push(latency_fact(1, Some(10_001)));
    let r = run(&file(json!(facts)));
    assert_eq!(rules(&r), ["disk.health"]);
    assert_eq!(r.findings[0].evidence, ["disk.latency_max_ms#disk-1"]);
    let mut facts = disk_facts(1, "Healthy", Some(10), Some(0));
    facts.push(latency_fact(1, Some(10_000)));
    assert!(run(&file(json!(facts))).findings.is_empty());
}

#[test]
fn blank_counters_on_a_usb_or_unreporting_drive_are_not_reported_never_zero() {
    // Health unsupported, every counter blank: no finding, and nothing is read as a 0 that looks fine.
    let mut facts = vec![json!({"id":"disk.health#disk-1","state":"unsupported","value":null})];
    facts.extend(disk_facts(1, "Healthy", None, None).into_iter().skip(1));
    facts.push(latency_fact(1, None));
    facts.push(json!({"id":"disk.temp#disk-1","state":"not_set","value":null}));
    let f = file(json!(facts));
    assert!(run(&f).findings.is_empty());
    let facts = Facts::new(&f, 0);
    assert_eq!(facts.number("disk.temp#disk-1"), None);
    assert_eq!(facts.number("disk.latency_max_ms#disk-1"), None);
}

#[test]
fn corrected_errors_hours_and_temperature_alone_never_raise_a_finding() {
    let mut facts = disk_facts(1, "Healthy", Some(10), Some(0));
    facts.push(json!({"id":"disk.errors_corrected#disk-1","state":"ok","value":5000}));
    facts.push(json!({"id":"disk.power_on_hours#disk-1","state":"ok","value":60000}));
    facts.push(json!({"id":"disk.temp#disk-1","state":"ok","value":68}));
    assert!(run(&file(json!(facts))).findings.is_empty());
}

fn update_failures(days_ago: &[i64]) -> serde_json::Value {
    let recs: Vec<serde_json::Value> = days_ago.iter().map(|d| json!({"at": fmt_time(parse_time(NOW).unwrap() - d * 86_400), "data": {}})).collect();
    json!({"id":"update.install_failed","state":"ok","value":{"records":recs}})
}

#[test]
fn repeated_update_install_failures_are_a_finding_and_a_couple_are_not() {
    assert!(run(&file(json!([update_failures(&[1, 5])]))).findings.is_empty());
    assert!(run(&file(json!([update_failures(&[1, 5, 20])]))).findings.is_empty(), "the third is outside 14 days");
    let r = run(&file(json!([update_failures(&[0, 5, 13])])));
    assert_eq!(rules(&r), ["update.repeated-failure"]);
    assert_eq!(r.findings[0].evidence, ["update.install_failed"]);
}

#[test]
fn a_nearly_full_windows_drive_is_a_finding_and_an_unread_one_is_not() {
    let free = |gb: i64| run(&file(json!([{"id":"disk.system_free_gb","state":"ok","value":gb}])));
    let r = free(10);
    assert_eq!(rules(&r), ["disk.system-low"]);
    assert_eq!(r.findings[0].evidence, ["disk.system_free_gb"]);
    assert!(free(11).findings.is_empty(), "11 GB is the top of Microsoft's range, so it is not below it");
    assert!(free(250).findings.is_empty());
    let unread = run(&file(json!([{"id":"disk.system_free_gb","state":"denied","value":null}])));
    assert!(unread.findings.is_empty(), "an unreadable drive is not a low drive");
}

#[test]
fn unknown_health_is_not_checked_not_fine() {
    let f = file(json!([{"id":"disk.health#disk-1","state":"denied","value":null}]));
    let r = run(&f);
    assert!(r.findings.is_empty());
    assert!(r.not_checked.contains(&"disk.health#disk-1".to_string()));
}

#[test]
fn an_unhealthy_drive_blocks_automatic_fixes() {
    let mut facts = disk_facts(1, "Unhealthy", None, None);
    facts.push(json!({"id":"svc.start#Dhcp","state":"ok","value":4}));
    facts.push(json!({"id":"sys.domain_joined","state":"ok","value":false}));
    facts.push(json!({"id":"sys.mdm_enrollments","state":"ok","value":0}));
    assert!(run(&file(json!(facts))).automatic_fixes.is_empty());
}

// ---- memory speed ----

fn ram_facts(cfg: Option<i64>, rated: Option<i64>) -> serde_json::Value {
    let one = |id: &str, v: Option<i64>| match v {
        Some(x) => json!({"id":id,"state":"ok","value":x}),
        None => json!({"id":id,"state":"not_set","value":null}),
    };
    json!([one("ram.configured_mts", cfg), one("ram.rated_mts", rated)])
}

#[test]
fn memory_a_tenth_or_more_below_its_reported_speed_is_an_information_finding() {
    let r = run(&file(ram_facts(Some(4800), Some(6000))));
    assert_eq!(rules(&r), ["ram.speed-below-rated"]);
    assert_eq!(r.findings[0].evidence, ["ram.configured_mts", "ram.rated_mts"]);
    // Exactly a tenth below still counts; one MT/s less than that does not.
    assert_eq!(rules(&run(&file(ram_facts(Some(5400), Some(6000))))), ["ram.speed-below-rated"]);
    assert!(run(&file(ram_facts(Some(5401), Some(6000)))).findings.is_empty());
}

#[test]
fn memory_at_or_above_its_reported_speed_is_quiet() {
    assert!(run(&file(ram_facts(Some(6000), Some(6000)))).findings.is_empty());
    assert!(run(&file(ram_facts(Some(6400), Some(6000)))).findings.is_empty());
}

#[test]
fn a_blank_memory_speed_is_not_read_as_zero() {
    assert!(run(&file(ram_facts(None, Some(6000)))).findings.is_empty());
    assert!(run(&file(ram_facts(Some(4800), None))).findings.is_empty());
    assert!(run(&file(ram_facts(Some(0), Some(6000)))).findings.is_empty());
}

// ---- screen refresh rate ----

fn display_facts(n: u32, current: Option<i64>, highest: Option<i64>) -> Vec<serde_json::Value> {
    let one = |id: String, v: Option<i64>| match v {
        Some(x) => json!({"id":id,"state":"ok","value":x}),
        None => json!({"id":id,"state":"not_set","value":null}),
    };
    vec![one(format!("display.refresh_millihz#display-{n}"), current), one(format!("display.max_refresh_millihz#display-{n}"), highest)]
}

#[test]
fn a_screen_below_its_highest_listed_rate_is_one_info_finding_with_both_numbers_as_evidence() {
    let r = run(&file(json!(display_facts(1, Some(59_940), Some(144_000)))));
    assert_eq!(rules(&r), ["display.refresh-below-max"]);
    assert_eq!(r.findings[0].evidence, ["display.refresh_millihz#display-1", "display.max_refresh_millihz#display-1"]);
}

#[test]
fn a_rate_that_rounds_to_the_highest_is_quiet() {
    for cur in [143_981, 144_000, 144_400] {
        assert!(run(&file(json!(display_facts(1, Some(cur), Some(144_000))))).findings.is_empty(), "{cur}");
    }
    assert!(run(&file(json!(display_facts(1, Some(60_000), Some(60_000))))).findings.is_empty());
}

#[test]
fn an_unknown_rate_is_neither_a_finding_nor_a_pass() {
    for facts in [display_facts(1, None, Some(144_000)), display_facts(1, Some(60_000), None), display_facts(1, None, None)] {
        let r = run(&file(json!(facts)));
        assert!(r.findings.is_empty());
    }
    let denied = file(json!([{"id":"display.refresh_millihz#display-1","state":"error","value":null}, {"id":"display.max_refresh_millihz#display-1","state":"ok","value":144000}]));
    let r = run(&denied);
    assert!(r.findings.is_empty());
    assert!(r.not_checked.contains(&"display.refresh_millihz#display-1".to_string()));
}

#[test]
fn each_screen_is_judged_alone_and_only_the_low_one_is_cited() {
    let mut facts = display_facts(1, Some(144_000), Some(144_000));
    facts.extend(display_facts(2, Some(60_000), Some(165_000)));
    let r = run(&file(json!(facts)));
    assert_eq!(rules(&r), ["display.refresh-below-max"]);
    assert_eq!(r.findings[0].evidence, ["display.refresh_millihz#display-2", "display.max_refresh_millihz#display-2"]);
}

#[test]
fn the_finding_reads_in_whole_hertz_is_info_level_and_makes_no_frame_rate_claim() {
    use crate::scan::view;
    let f = file(json!(display_facts(1, Some(59_940), Some(144_000))));
    let r = run(&f);
    let v = serde_json::to_value(view(&f, &r, None, parse_time(NOW).unwrap(), String::new())).unwrap();
    let x = &v["findings"][0];
    assert_eq!(x["severity"], "info");
    assert_eq!(x["handling"], "none", "Lathe never changes a display setting");
    let ev: Vec<&str> = x["evidence"].as_array().unwrap().iter().map(|e| e.as_str().unwrap()).collect();
    assert_eq!(ev, ["Screen refresh rate (display-1): 60 Hz", "Screen's highest listed refresh rate (display-1): 144 Hz"]);
    let why = x["why"].as_str().unwrap().to_lowercase();
    for needle in ["advanced display", "cable", "clean driver", "edid"] {
        assert!(why.contains(needle), "the steps should mention {needle}");
    }
    assert!(!why.contains("fps") && !why.contains("smoother"), "no promise about frames");
}
// ---- battery wear ----

fn battery(design: i64, full: i64) -> serde_json::Value {
    json!([{"id":"battery.design_capacity","state":"ok","value":design},{"id":"battery.full_capacity","state":"ok","value":full}])
}

#[test]
fn a_battery_holding_under_70_percent_is_reported_with_both_readings() {
    let r = run(&file(battery(50_000, 34_000)));
    assert_eq!(rules(&r), ["battery.worn"]);
    assert_eq!(r.findings[0].evidence, ["battery.design_capacity", "battery.full_capacity"]);
}

#[test]
fn a_battery_at_70_percent_or_more_is_quiet() {
    assert!(run(&file(battery(50_000, 35_000))).findings.is_empty());
    assert!(run(&file(battery(50_000, 49_000))).findings.is_empty());
}

#[test]
fn readings_that_cannot_be_true_say_nothing() {
    assert!(run(&file(battery(0, 0))).findings.is_empty());
    assert!(run(&file(battery(50_000, 0))).findings.is_empty(), "zero full charge is a failed read, not a dead battery");
    assert!(run(&file(battery(40_000, 55_000))).findings.is_empty(), "more than the design is a bad reading");
}

#[test]
fn an_unread_or_missing_battery_is_not_checked_not_fine() {
    let f = file(json!([{"id":"battery.design_capacity","state":"denied","value":null},{"id":"battery.full_capacity","state":"ok","value":10}]));
    let r = run(&f);
    assert!(r.findings.is_empty());
    assert!(r.not_checked.contains(&"battery.design_capacity".to_string()));
    let desktop = file(json!([{"id":"battery.design_capacity","state":"not_set","value":null}]));
    assert!(run(&desktop).findings.is_empty());
}


fn gpu(alias: &str, name: &str, date: &str) -> Vec<serde_json::Value> {
    vec![
        json!({"id": format!("sys.gpu.name#{alias}"), "state": "ok", "value": name}),
        json!({"id": format!("sys.gpu.driver_date#{alias}"), "state": "ok", "value": date}),
    ]
}

#[test]
fn a_graphics_driver_a_year_old_is_info_and_microsoft_adapters_and_bad_dates_are_skipped() {
    let run_with = |v: Vec<serde_json::Value>| run(&file(serde_json::Value::Array(v)));
    assert!(run_with(gpu("gpu-1", "NVIDIA GeForce RTX 4070", "2026-06-01T00:00:00Z")).findings.is_empty(), "six months is fine");
    let r = run_with(gpu("gpu-1", "NVIDIA GeForce RTX 4070", "2025-11-01T00:00:00Z"));
    assert_eq!(rules(&r), ["gpu.driver-old"]);
    assert_eq!(r.findings[0].evidence, ["sys.gpu.driver_date#gpu-1"]);
    assert!(run_with(gpu("gpu-1", "Microsoft Basic Display Adapter", "2006-06-21T00:00:00Z")).findings.is_empty());
    assert!(run_with(gpu("gpu-1", "AMD Radeon", "2099-01-01T00:00:00Z")).findings.is_empty(), "a date in the future says nothing");
    assert!(run_with(gpu("gpu-1", "AMD Radeon", "not a date")).findings.is_empty());
}

fn low_vm(days_ago: &[i64]) -> serde_json::Value {
    let recs: Vec<serde_json::Value> = days_ago.iter().map(|d| json!({"at": fmt_time(parse_time(NOW).unwrap() - d * 86_400), "data": {}})).collect();
    json!({"id":"mem.low_virtual","state":"ok","value":{"records":recs}})
}

#[test]
fn low_virtual_memory_is_info_once_and_a_warning_when_repeated() {
    assert!(run(&file(json!([low_vm(&[]), ]))).findings.is_empty(), "none is nothing");
    assert!(run(&file(json!([low_vm(&[40])]))).findings.is_empty(), "older than 30 days is nothing");
    assert_eq!(rules(&run(&file(json!([low_vm(&[2, 10])])))), ["memory.low-virtual"]);
    let r = run(&file(json!([low_vm(&[1, 5, 20])])));
    assert_eq!(rules(&r), ["memory.low-virtual-repeated"]);
    assert!(r.findings[0].evidence.iter().all(|e| e.starts_with("mem.low_virtual@")), "no page-file fact in the file, so none in the evidence");
}

#[test]
fn documents_in_onedrive_is_info_only_when_the_fact_is_true() {
    let doc = |v: serde_json::Value, state: &str| file(json!([{"id":"sys.documents_in_onedrive","state":state,"value":v}]));
    assert_eq!(rules(&run(&doc(json!(true), "ok"))), ["saves.documents-onedrive"]);
    assert!(run(&doc(json!(false), "ok")).findings.is_empty());
    assert!(run(&doc(json!(null), "denied")).findings.is_empty(), "an unreadable value says nothing");
}

#[test]
fn every_finding_shows_its_evidence_tier_in_how_lathe_decided() {
    let r = run(&file(json!([{"id":"gpu.timeout","state":"ok","value":{"records":[
        {"at":"2026-12-22T10:00:00Z","data":{}},{"at":"2026-12-22T09:00:00Z","data":{}},{"at":"2026-12-22T08:00:00Z","data":{}}]}}])));
    assert_eq!(rules(&r), ["gpu.hang"]);
    let f = file(json!([{"id":"gpu.timeout","state":"ok","value":{"records":[
        {"at":"2026-12-22T10:00:00Z","data":{}},{"at":"2026-12-22T09:00:00Z","data":{}},{"at":"2026-12-22T08:00:00Z","data":{}}]}}]));
    let view = crate::scan::view::view(&f, &r, None, parse_time(NOW).unwrap(), String::new());
    assert_eq!(view.findings[0].work.evidence_tier, "measured");
}

#[test]
fn game_folder_exclusions_show_only_when_listed_and_a_denied_read_says_nothing() {
    let ex = |v: serde_json::Value, state: &str| file(json!([{"id":"defender.exclusions","state":state,"value":v}]));
    let r = run(&ex(json!({"count": 2, "game_folders": ["steamapps\\common"]}), "ok"));
    assert_eq!(rules(&r), ["defender.game-exclusions"]);
    assert_eq!(r.findings[0].evidence, ["defender.exclusions"]);
    assert!(run(&ex(json!({"count": 3, "game_folders": []}), "ok")).findings.is_empty(), "exclusions that are not game folders are not listed");
    let denied = run(&ex(json!(null), "denied"));
    assert!(denied.findings.is_empty(), "without admin it is not checked, not fine");
    assert!(denied.not_checked.contains(&"defender.exclusions".to_string()), "and the report says so");
}
