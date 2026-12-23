//! Recurring errors digest: the Windows error events (level "Error") that keep coming back, grouped by log,
//! source and event id, from the `errors.recurring` fact.
//!
//! Read-only and explanatory. A healthy PC logs a few errors every week, so only groups that repeat on several
//! separate days are shown, and the digest never says a PC is fine or unhealthy: it states what was counted.
//! It is not a finding, never feeds a rule, and never offers a change.

use super::ai_input::fmt_time;
use super::fact::{parse_time, Facts, Time};
use serde::Serialize;

/// A group is shown only if it happened at least this many times...
const MIN_COUNT: i64 = 5;
/// ...on at least this many different days.
const MIN_DAYS: i64 = 3;
/// At most this many groups are shown.
const MAX_ITEMS: usize = 20;
/// Longest source name kept. Anything longer is not a real source name.
const MAX_NAME: usize = 120;

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct RecurringError {
    /// "System" or "Application".
    pub log: String,
    /// The event source, as Windows names it.
    pub source: String,
    pub event_id: i64,
    pub count: i64,
    pub days: i64,
    pub first: String,
    pub last: String,
    /// One plain sentence of what was counted.
    pub text: String,
    /// Set only for the few groups that Microsoft documents as ordinary on healthy PCs.
    pub common_note: Option<&'static str>,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ErrorDigest {
    /// False when the events could not be read; then `items` is empty and that means "not checked", not "none".
    pub checked: bool,
    /// True when the log held more errors than the collector counted, so the numbers are lower bounds.
    pub truncated: bool,
    pub items: Vec<RecurringError>,
    /// How many groups were seen only a few times and left out.
    pub left_out: usize,
}

/// Groups that Microsoft documents as normal and safe to ignore. The list is short on purpose: a source is
/// added only with a Microsoft page that says so.
fn common_note(log: &str, source: &str, id: i64) -> Option<&'static str> {
    // learn.microsoft.com, "DCOM event ID 10016 is logged in Windows" (the event is expected and can be ignored).
    if log == "System" && source == "Microsoft-Windows-DistributedCOM" && id == 10016 {
        return Some("Microsoft says this event is logged on ordinary Windows PCs and can be ignored.");
    }
    None
}

fn clean_name(s: &str) -> Option<&str> {
    let t = s.trim();
    if t.is_empty() || t.chars().count() > MAX_NAME || t.chars().any(|c| c.is_control()) {
        return None;
    }
    Some(t)
}

fn date_of(t: Time) -> String {
    fmt_time(t).chars().take(10).collect()
}

pub fn error_digest(facts: &Facts) -> ErrorDigest {
    let id = "errors.recurring";
    let Some(value) = facts.value(id) else {
        return ErrorDigest { checked: false, truncated: false, items: vec![], left_out: 0 };
    };
    let truncated = value.get("truncated").and_then(|v| v.as_bool()).unwrap_or(false);
    let Some(groups) = value.get("groups").and_then(|g| g.as_array()) else {
        // A fact that says "ok" but has no list is a collector problem, not an empty log.
        return ErrorDigest { checked: false, truncated, items: vec![], left_out: 0 };
    };
    let mut items = Vec::new();
    let mut left_out = 0;
    for g in groups {
        let (Some(log), Some(source), Some(event_id), Some(count), Some(days)) = (
            g.get("log").and_then(|v| v.as_str()),
            g.get("source").and_then(|v| v.as_str()).and_then(clean_name),
            g.get("eventId").and_then(|v| v.as_i64()),
            g.get("count").and_then(|v| v.as_i64()),
            g.get("days").and_then(|v| v.as_i64()),
        ) else {
            continue;
        };
        let (Some(first), Some(last)) = (
            g.get("first").and_then(|v| v.as_str()).and_then(parse_time),
            g.get("last").and_then(|v| v.as_str()).and_then(parse_time),
        ) else {
            continue;
        };
        // Impossible numbers or a time in the future are dropped, not shown.
        if !matches!(log, "System" | "Application") || !(0..=65_535).contains(&event_id) || count < 1 || days < 1 || days > count || first > last || last - facts.now > 5 * 60 {
            continue;
        }
        if count < MIN_COUNT || days < MIN_DAYS {
            left_out += 1;
            continue;
        }
        let text = format!("Logged {count} times on {days} different days, from {} to {}.", date_of(first), date_of(last));
        items.push(RecurringError {
            log: log.to_string(),
            source: source.to_string(),
            event_id,
            count,
            days,
            first: fmt_time(first),
            last: fmt_time(last),
            text,
            common_note: common_note(log, source, event_id),
        });
    }
    items.sort_by(|a, b| b.days.cmp(&a.days).then(b.count.cmp(&a.count)).then(a.source.cmp(&b.source)).then(a.event_id.cmp(&b.event_id)));
    if items.len() > MAX_ITEMS {
        left_out += items.len() - MAX_ITEMS;
        items.truncate(MAX_ITEMS);
    }
    ErrorDigest { checked: true, truncated, items, left_out }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::scan::FactFile;

    const NOW: &str = "2026-12-22T12:00:00Z";

    fn digest(value: Option<serde_json::Value>, state: &str) -> ErrorDigest {
        let f = serde_json::json!({"id": "errors.recurring", "value": value, "state": state, "readAt": NOW});
        let file: FactFile = serde_json::from_value(serde_json::json!({"format": "pcopti.facts", "version": 1, "facts": [f]})).unwrap();
        error_digest(&Facts::new(&file, parse_time(NOW).unwrap()))
    }

    fn group(log: &str, src: &str, id: i64, count: i64, days: i64) -> serde_json::Value {
        serde_json::json!({"log": log, "source": src, "eventId": id, "count": count, "days": days, "first": "2026-12-01T08:00:00Z", "last": "2026-12-21T08:00:00Z"})
    }

    #[test]
    fn not_read_is_not_checked_never_none() {
        let d = digest(None, "denied");
        assert!(!d.checked && d.items.is_empty());
        let d = digest(Some(serde_json::json!({"truncated": false})), "ok");
        assert!(!d.checked);
    }

    #[test]
    fn empty_list_is_checked_and_empty() {
        let d = digest(Some(serde_json::json!({"truncated": false, "groups": []})), "ok");
        assert!(d.checked && d.items.is_empty() && d.left_out == 0);
    }

    #[test]
    fn only_repeating_groups_are_shown() {
        let v = serde_json::json!({"truncated": false, "groups": [
            group("System", "Disk", 7, 40, 12),
            group("System", "Rare", 1, 4, 4),     // too few
            group("System", "Burst", 2, 90, 1),   // one bad day
            group("Application", "SideBySide", 33, 6, 3),
        ]});
        let d = digest(Some(v), "ok");
        let names: Vec<_> = d.items.iter().map(|i| i.source.as_str()).collect();
        assert_eq!(names, ["Disk", "SideBySide"]);
        assert_eq!(d.left_out, 2);
        assert!(d.items[0].text.contains("40 times on 12 different days"));
    }

    #[test]
    fn dcom_10016_is_noted_as_common_and_is_still_listed() {
        let v = serde_json::json!({"truncated": false, "groups": [group("System", "Microsoft-Windows-DistributedCOM", 10016, 300, 25), group("System", "Microsoft-Windows-DistributedCOM", 10010, 10, 5)]});
        let d = digest(Some(v), "ok");
        assert!(d.items[0].common_note.is_some());
        assert!(d.items[1].common_note.is_none());
    }

    #[test]
    fn nothing_here_gives_a_verdict() {
        let v = serde_json::json!({"truncated": true, "groups": [group("System", "Disk", 7, 40, 12)]});
        let d = digest(Some(v), "ok");
        assert!(d.truncated);
        let all = format!("{:?}", d).to_ascii_lowercase();
        for w in ["healthy", "unhealthy", "dangerous", "failing", "broken", "fix", "should", "critical", "problem"] {
            assert!(!all.contains(w), "{w}");
        }
    }

    #[test]
    fn hostile_and_impossible_entries_are_dropped() {
        let v = serde_json::json!({"truncated": false, "groups": [
            group("System", "bad\nname", 1, 50, 9),
            group("System", &"x".repeat(500), 1, 50, 9),
            group("Security", "Audit", 1, 50, 9),
            group("System", "Neg", -4, 50, 9),
            group("System", "BigId", 70000, 50, 9),
            group("System", "DaysOverCount", 1, 5, 9),
            group("System", "ZeroDays", 1, 5, 0),
            {"log": "System", "source": "Future", "eventId": 1, "count": 50, "days": 9, "first": "2026-12-01T08:00:00Z", "last": "2027-01-01T08:00:00Z"},
            {"log": "System", "source": "Backwards", "eventId": 1, "count": 50, "days": 9, "first": "2026-12-21T08:00:00Z", "last": "2026-12-01T08:00:00Z"},
            {"log": "System", "source": "NoTimes", "eventId": 1, "count": 50, "days": 9},
            {"source": "NoLog"}, 7, "text", null,
        ]});
        let d = digest(Some(v), "ok");
        assert!(d.checked && d.items.is_empty(), "{:?}", d.items);
    }

    #[test]
    fn list_is_capped_and_sorted_by_days_then_count() {
        let mut gs: Vec<_> = (0..30).map(|i| group("System", &format!("S{i:02}"), i, 10 + i, 4)).collect();
        gs.push(group("System", "Most", 1, 20, 15));
        let d = digest(Some(serde_json::json!({"truncated": false, "groups": gs})), "ok");
        assert_eq!(d.items.len(), MAX_ITEMS);
        assert_eq!(d.items[0].source, "Most");
        assert_eq!(d.items[1].source, "S29");
        assert_eq!(d.left_out, 11);
    }

    #[test]
    fn normal_noisy_pc_shows_only_counts() {
        // The fixture of a healthy PC with ordinary noise: lists it, without any alarm words.
        let root = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("tests/fixtures/pcs/healthy-noisy.json");
        let file: FactFile = serde_json::from_str(&std::fs::read_to_string(root).unwrap()).unwrap();
        let now = parse_time("2026-12-22T12:00:00Z").unwrap();
        let d = error_digest(&Facts::new(&file, now));
        assert!(d.checked);
        assert!(!d.items.is_empty());
        assert!(d.items.iter().all(|i| i.text.starts_with("Logged ")));
        assert!(d.items.iter().any(|i| i.common_note.is_some()));
    }
}
