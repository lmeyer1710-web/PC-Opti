//! Windows' own Reliability Monitor records as a timeline: how many application failures, Windows failures and
//! other failures it logged each day, from the collector's `reliability.records` fact. Counts only.
//!
//! This is another source beside the event logs, not a replacement: the same crash can appear here and in
//! `app.crash`, so the two are never added together. The grouping by source name is the author's reading of the
//! names Windows uses and has not been checked on a real PC; a source it does not know counts as "other".

use super::ai_input::fmt_time;
use super::fact::Facts;
use serde::Serialize;
use std::collections::BTreeMap;

const DAYS: i64 = 30;

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ReliabilityDay {
    /// "YYYY-MM-DD", UTC.
    pub day: String,
    pub app_failures: u32,
    pub windows_failures: u32,
    pub other: u32,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ReliabilityTimeline {
    /// False when the records could not be read; then there are no days and that means "not checked".
    pub checked: bool,
    /// Oldest first; only days with at least one record.
    pub days: Vec<ReliabilityDay>,
    /// True when the collector stopped at its record limit, so the oldest days may be short.
    pub truncated: bool,
}

fn category(source: &str) -> usize {
    match source {
        "Application Error" | "Application Hang" => 0,
        "Microsoft-Windows-WER-SystemErrorReporting" | "Microsoft-Windows-Kernel-Power" | "Windows Error Reporting" => 1,
        _ => 2,
    }
}

pub fn reliability_timeline(facts: &Facts) -> ReliabilityTimeline {
    let Some(v) = facts.value("reliability.records") else { return ReliabilityTimeline { checked: false, days: vec![], truncated: false } };
    let mut per: BTreeMap<i64, [u32; 3]> = BTreeMap::new();
    for r in facts.records("reliability.records", DAYS) {
        let source = r.data.get("Source").map(String::as_str).unwrap_or("");
        per.entry(r.at.div_euclid(86_400)).or_default()[category(source)] += 1;
    }
    let days = per
        .into_iter()
        .map(|(d, c)| ReliabilityDay { day: fmt_time(d * 86_400)[..10].to_string(), app_failures: c[0], windows_failures: c[1], other: c[2] })
        .collect();
    ReliabilityTimeline { checked: true, days, truncated: v.get("truncated").and_then(|t| t.as_bool()).unwrap_or(false) }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::scan::{parse_time, FactFile};
    use serde_json::json;

    fn timeline(fact: serde_json::Value) -> ReliabilityTimeline {
        let mut fact = fact;
        fact["readAt"] = json!("2026-12-22T12:00:00Z");
        let file: FactFile = serde_json::from_value(json!({"format":"pcopti.facts","version":1,"facts":[fact]})).unwrap();
        reliability_timeline(&Facts::new(&file, parse_time("2026-12-22T12:00:00Z").unwrap()))
    }

    fn rec(at: &str, source: &str) -> serde_json::Value {
        json!({"at": at, "eventId": 1000, "data": {"Source": source, "Product": "Game"}})
    }

    #[test]
    fn records_are_counted_per_day_and_kind_oldest_first() {
        let t = timeline(json!({"id":"reliability.records","state":"ok","value":{"read":4,"count":4,"truncated":false,"records":[
            rec("2026-12-21T10:00:00Z", "Application Error"),
            rec("2026-12-21T11:00:00Z", "Application Hang"),
            rec("2026-12-20T09:00:00Z", "Microsoft-Windows-Kernel-Power"),
            rec("2026-12-20T09:30:00Z", "SomethingNew"),
        ]}}));
        assert!(t.checked && !t.truncated);
        assert_eq!(t.days.len(), 2);
        assert_eq!(t.days[0], ReliabilityDay { day: "2026-12-20".into(), app_failures: 0, windows_failures: 1, other: 1 });
        assert_eq!(t.days[1], ReliabilityDay { day: "2026-12-21".into(), app_failures: 2, windows_failures: 0, other: 0 });
    }

    #[test]
    fn a_failed_read_is_not_checked_and_old_records_are_left_out() {
        assert!(!timeline(json!({"id":"reliability.records","state":"denied","value":null})).checked);
        let t = timeline(json!({"id":"reliability.records","state":"ok","value":{"read":1,"count":1,"truncated":true,"records":[rec("2026-10-01T00:00:00Z", "Application Error")]}}));
        assert!(t.checked && t.days.is_empty() && t.truncated);
    }
}
