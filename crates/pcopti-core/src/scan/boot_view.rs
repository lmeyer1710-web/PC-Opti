//! Startup times as a list for the timeline: how long each recent Windows start took, from the
//! `boot.time` events the collector already reads (Diagnostics-Performance 100). Nothing new is read.
//!
//! This only shows the numbers and their median. Whether starts got slower is the rule `boot.slower`'s job;
//! this view never says so and never says why.

use super::ai_input::fmt_time;
use super::fact::{Facts, Time};
use serde::Serialize;

/// Starts older than this are not shown (the scan window).
const DAYS: i64 = 30;
/// At most this many starts are returned (the newest).
const MAX_POINTS: usize = 60;
/// A start that "took" more than a day is a bad record, not a start.
const MAX_MS: i64 = 86_400_000;

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct BootPoint {
    /// When Windows finished starting, "YYYY-MM-DDTHH:MM:SSZ".
    pub at: String,
    /// Whole seconds, rounded down; never 0.
    pub seconds: i64,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct BootHistory {
    /// False when the events could not be read; then there are no points and that means "not checked".
    pub checked: bool,
    /// Oldest first, so a chart can draw left to right.
    pub points: Vec<BootPoint>,
    pub median_seconds: Option<i64>,
}

pub fn boot_history(facts: &Facts) -> BootHistory {
    if facts.value("boot.time").is_none() {
        return BootHistory { checked: false, points: vec![], median_seconds: None };
    }
    let mut starts: Vec<(Time, i64)> = facts
        .records("boot.time", DAYS)
        .iter()
        .filter_map(|r| Some((r.at, r.data.get("BootTime")?.trim().parse::<i64>().ok()?)))
        .filter(|(_, ms)| (1000..=MAX_MS).contains(ms))
        .map(|(at, ms)| (at, ms / 1000))
        .collect();
    starts.sort_by(|a, b| a.0.cmp(&b.0));
    if starts.len() > MAX_POINTS {
        starts.drain(..starts.len() - MAX_POINTS);
    }
    let median_seconds = if starts.is_empty() {
        None
    } else {
        let mut s: Vec<i64> = starts.iter().map(|(_, s)| *s).collect();
        s.sort_unstable();
        Some(s[s.len() / 2])
    };
    BootHistory { checked: true, points: starts.into_iter().map(|(at, seconds)| BootPoint { at: fmt_time(at), seconds }).collect(), median_seconds }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::scan::{parse_time, FactFile};

    const NOW: &str = "2026-12-22T12:00:00Z";

    fn run(fact: serde_json::Value) -> BootHistory {
        let file: FactFile = serde_json::from_value(serde_json::json!({"format": "pcopti.facts", "version": 1, "facts": [fact]})).unwrap();
        boot_history(&Facts::new(&file, parse_time(NOW).unwrap()))
    }

    fn rec(days_ago: i64, data: serde_json::Value) -> serde_json::Value {
        serde_json::json!({"at": fmt_time(parse_time(NOW).unwrap() - days_ago * 86_400), "data": data})
    }

    fn fact(records: Vec<serde_json::Value>) -> serde_json::Value {
        serde_json::json!({"id": "boot.time", "state": "ok", "value": {"records": records}, "readAt": NOW})
    }

    #[test]
    fn lists_starts_oldest_first_with_a_median() {
        let h = run(fact(vec![
            rec(1, serde_json::json!({"BootTime": "30000"})),
            rec(5, serde_json::json!({"BootTime": "20000"})),
            rec(3, serde_json::json!({"BootTime": "25000"})),
        ]));
        assert!(h.checked);
        assert_eq!(h.points.iter().map(|p| p.seconds).collect::<Vec<_>>(), [20, 25, 30]);
        assert_eq!(h.median_seconds, Some(25));
    }

    #[test]
    fn unreadable_is_not_checked_and_no_events_is_checked_and_empty() {
        let denied = run(serde_json::json!({"id": "boot.time", "state": "denied", "value": null, "readAt": NOW}));
        assert!(!denied.checked && denied.points.is_empty() && denied.median_seconds.is_none());
        let none = run(fact(vec![]));
        assert!(none.checked && none.points.is_empty() && none.median_seconds.is_none());
    }

    #[test]
    fn bad_records_are_left_out() {
        let h = run(fact(vec![
            rec(1, serde_json::json!({})),
            rec(2, serde_json::json!({"BootTime": "soon"})),
            rec(3, serde_json::json!({"BootTime": "-5000"})),
            rec(4, serde_json::json!({"BootTime": "0"})),
            rec(5, serde_json::json!({"BootTime": "500"})),
            rec(6, serde_json::json!({"BootTime": "999999999999"})),
            rec(7, serde_json::json!({"BootTime": " 40000 "})),
            rec(60, serde_json::json!({"BootTime": "41000"})), // outside the window
            rec(-2, serde_json::json!({"BootTime": "42000"})), // dated in the future
        ]));
        assert_eq!(h.points.iter().map(|p| p.seconds).collect::<Vec<_>>(), [40]);
    }

    #[test]
    fn only_the_newest_sixty_are_kept() {
        let recs: Vec<_> = (0..90).map(|i| rec(i % 29, serde_json::json!({"BootTime": format!("{}", 10_000 + i * 1000)}))).collect();
        let h = run(fact(recs));
        assert_eq!(h.points.len(), MAX_POINTS);
        assert!(h.points.windows(2).all(|w| w[0].at <= w[1].at));
    }

    #[test]
    fn it_never_gives_a_verdict() {
        let h = run(fact(vec![rec(1, serde_json::json!({"BootTime": "90000"}))]));
        let s = format!("{h:?}").to_ascii_lowercase();
        for w in ["slow", "fast", "healthy", "problem", "should"] {
            assert!(!s.contains(w), "{w}");
        }
    }
}
