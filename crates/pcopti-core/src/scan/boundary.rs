//! Boundary tests for five key rules. Each threshold is pinned from both sides, so changing a count, a window or a
//! ratio by one makes a test here fail. A rule that quietly got stricter or looser would otherwise pass every test.
use super::ai_input::fmt_time;
use super::*;
use serde_json::{json, Value};

const NOW: &str = "2026-12-22T12:00:00Z";

fn run(facts: Vec<Value>) -> Vec<&'static str> {
    let facts: Vec<Value> = facts.into_iter().map(|mut f| { f["readAt"] = json!(NOW); f }).collect();
    let file: FactFile = serde_json::from_value(json!({"format":"pcopti.facts","version":1,"facts":facts})).unwrap();
    evaluate(&file, parse_time(NOW).unwrap()).findings.iter().map(|f| f.rule).collect()
}

fn ago(hours: i64) -> String {
    fmt_time(parse_time(NOW).unwrap() - hours * 3600)
}

/// A fact with one record per entry of `hours_ago`.
fn events(id: &str, hours_ago: &[i64]) -> Value {
    let recs: Vec<Value> = hours_ago.iter().map(|h| json!({"at": ago(*h), "data": {}})).collect();
    json!({"id": id, "state": "ok", "value": {"records": recs}})
}

const DAY: i64 = 24;

#[test]
fn three_graphics_timeouts_in_seven_days_and_no_fewer_or_older() {
    assert_eq!(run(vec![events("gpu.timeout", &[1, 50, 7 * DAY - 1])]), ["gpu.hang"]);
    assert!(run(vec![events("gpu.timeout", &[1, 50])]).is_empty(), "two is not enough");
    assert!(run(vec![events("gpu.timeout", &[1, 50, 7 * DAY + 1])]).is_empty(), "the third is outside the week");
}

#[test]
fn three_drive_retries_in_seven_days_and_no_fewer_or_older() {
    assert_eq!(run(vec![events("disk.event#153", &[1, 50, 7 * DAY - 1])]), ["disk.errors"]);
    assert!(run(vec![events("disk.event#153", &[1, 50])]).is_empty());
    assert!(run(vec![events("disk.event#153", &[1, 50, 7 * DAY + 1])]).is_empty());
}

#[test]
fn a_blue_screen_record_counts_for_thirty_days_and_not_longer() {
    assert_eq!(run(vec![events("crash.bugcheck", &[30 * DAY - 1])]), ["crash.bugcheck"]);
    assert!(run(vec![events("crash.bugcheck", &[30 * DAY + 1])]).is_empty());
    assert_eq!(run(vec![events("crash.bugcheck", &[1, 2])]), ["crash.bugcheck"], "one is enough, two do not make a second finding");
}

#[test]
fn only_the_fatal_hardware_error_ids_are_fatal_and_one_is_enough() {
    for id in ["hw.whea#18", "hw.whea#20", "hw.whea#46"] {
        assert_eq!(run(vec![events(id, &[30 * DAY - 1])]), ["hw.whea-fatal"], "{id}");
        assert!(run(vec![events(id, &[30 * DAY + 1])]).is_empty(), "{id} outside the window");
    }
    for id in ["hw.whea#17", "hw.whea#19", "hw.whea#47"] {
        assert!(!run(vec![events(id, &[1])]).contains(&"hw.whea-fatal"), "{id} is a corrected error, never fatal");
    }
}

fn boots(ms: &[i64]) -> Value {
    // Newest first, one start every two days.
    let recs: Vec<Value> = ms.iter().enumerate().map(|(i, t)| json!({"at": ago(24 * (2 * i as i64 + 1)), "data": {"BootTime": t.to_string()}})).collect();
    json!({"id": "boot.time", "state": "ok", "value": {"records": recs}})
}

#[test]
fn slower_starts_need_six_starts_one_and_a_half_times_and_twenty_seconds() {
    // Three recent at 60 s against three earlier at 40 s: exactly 1.5x and 20 s more is the edge.
    assert_eq!(run(vec![boots(&[60_000, 60_000, 60_000, 40_000, 40_000, 40_000])]), ["boot.slower"]);
    assert!(run(vec![boots(&[60_000, 60_000, 60_000, 40_000, 40_000])]).is_empty(), "five starts are not enough to compare");
    assert!(run(vec![boots(&[59_999, 59_999, 59_999, 40_000, 40_000, 40_000])]).is_empty(), "a hair under one and a half times");
    // Ratio holds but the gain is under 20 s: 19.999 s.
    assert!(run(vec![boots(&[29_999, 29_999, 29_999, 10_000, 10_000, 10_000])]).is_empty(), "twenty seconds less one millisecond");
    assert_eq!(run(vec![boots(&[30_000, 30_000, 30_000, 10_000, 10_000, 10_000])]), ["boot.slower"], "exactly twenty seconds");
    // The median ignores one odd start.
    assert!(run(vec![boots(&[200_000, 40_000, 40_000, 40_000, 40_000, 40_000])]).is_empty());
}
