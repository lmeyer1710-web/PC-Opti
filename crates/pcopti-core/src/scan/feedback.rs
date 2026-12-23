//! "This was wrong": the person says a finding does not fit their PC, with a reason. It is stored on this PC only,
//! can be exported to a file the person picks, and is never sent anywhere. A developer can read the export to see
//! which rules misfire; nothing here changes a rule by itself.
//!
//! What is kept is the rule, the date, the reason the person typed, and the evidence lines the finding showed. The
//! evidence lines hold counts and fact names, not values from the PC. A damaged file reads as an empty list.

use super::view::FindingView;
use super::{fmt_time, redact_text, Time};
use serde::{Deserialize, Serialize};
use serde_json::json;
use std::collections::BTreeMap;

pub const MAX_REASON: usize = 300;
pub const MAX_ENTRIES: usize = 500;
const MAX_EVIDENCE: usize = 10;
const MAX_LINE: usize = 200;

#[derive(Serialize, Deserialize, Clone, Debug, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct Entry {
    pub rule: String,
    pub severity: String,
    /// `YYYY-MM-DD HH:MM:SS`, local to the scan's clock as the rest of the app shows it.
    pub at: String,
    pub reason: String,
    pub evidence: Vec<String>,
}

#[derive(Serialize, Deserialize, Clone, Debug, Default, PartialEq, Eq)]
pub struct Feedback {
    pub format: String,
    pub version: u32,
    pub entries: Vec<Entry>,
}

impl Feedback {
    /// A damaged or unknown file is an empty list, never an error that blocks the screen.
    pub fn parse(text: &str) -> Feedback {
        match serde_json::from_str::<Feedback>(text) {
            Ok(f) if f.format == "pcopti.feedback" && f.version == 1 => f,
            _ => Feedback { format: "pcopti.feedback".into(), version: 1, entries: vec![] },
        }
    }

    pub fn to_json(&self) -> String {
        serde_json::to_string_pretty(self).expect("plain data serialises")
    }

    /// Adds "this was wrong" for a finding of the last scan. The same rule with the same reason is kept once.
    pub fn add(&mut self, f: &FindingView, reason: &str, now: Time) -> Result<(), String> {
        let reason = reason.split_whitespace().collect::<Vec<_>>().join(" ");
        if reason.is_empty() {
            return Err("Say in a few words what was wrong, so the rule can be fixed.".into());
        }
        if reason.chars().count() > MAX_REASON {
            return Err(format!("Keep it under {MAX_REASON} characters."));
        }
        if self.entries.iter().any(|e| e.rule == f.id && e.reason == reason) {
            return Ok(());
        }
        if self.entries.len() >= MAX_ENTRIES {
            return Err("The list is full. Remove some entries or export it first.".into());
        }
        self.entries.push(Entry {
            rule: f.id.clone(),
            severity: f.severity.to_string(),
            at: fmt_time(now),
            reason,
            evidence: f.evidence.iter().take(MAX_EVIDENCE).map(|e| e.chars().take(MAX_LINE).collect()).collect(),
        });
        Ok(())
    }

    /// Removes the entry at `index`. Returns whether there was one.
    pub fn remove(&mut self, index: usize) -> bool {
        if index < self.entries.len() {
            self.entries.remove(index);
            true
        } else {
            false
        }
    }

    /// The export: every entry with its text cleaned of names and addresses, and how often each rule was reported
    /// wrong. `private` are words to remove (user, PC and domain names).
    pub fn export_json(&self, app_version: &str, private: &[String]) -> String {
        let mut per_rule: BTreeMap<&str, usize> = BTreeMap::new();
        for e in &self.entries {
            *per_rule.entry(e.rule.as_str()).or_default() += 1;
        }
        let entries: Vec<_> = self
            .entries
            .iter()
            .map(|e| json!({"rule": e.rule, "severity": e.severity, "at": e.at, "reason": redact_text(&e.reason, private), "evidence": e.evidence.iter().map(|l| redact_text(l, private)).collect::<Vec<_>>()}))
            .collect();
        let doc = json!({
            "format": "pcopti.feedback-export",
            "version": 1,
            "madeBy": format!("Lathe {app_version}"),
            "note": "Made on this PC because you asked. Lathe did not send it anywhere. Names, addresses and user names are removed; read it before you share it.",
            "reportedWrongByRule": per_rule,
            "entries": entries,
        });
        serde_json::to_string_pretty(&doc).expect("plain data serialises")
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::scan::view::WorkView;

    fn finding(id: &str) -> FindingView {
        FindingView {
            id: id.into(),
            area: "Network",
            severity: "warn",
            title: "t",
            line: "l",
            why: "w",
            evidence: vec!["Wi-Fi disconnects: 14 in the last 30 days".into(), r"log at C:\Users\Louis\x.log from 192.168.0.9".into()],
            handling: "manual",
            state: "open",
            changes: vec![],
            restart: false,
            work: WorkView { rule: id.into(), trigger: "", evidence_tier: "", facts: vec![] },
        }
    }

    #[test]
    fn a_reason_is_required_short_and_kept_once() {
        let mut f = Feedback::parse("");
        let w = finding("wifi.driver-drops");
        assert!(f.add(&w, "   ", 0).is_err());
        assert!(f.add(&w, &"x".repeat(301), 0).is_err());
        f.add(&w, "My router restarts every night,\n so these are expected", 1_800_000_000).unwrap();
        f.add(&w, "My router restarts every night, so these are expected", 1_800_000_100).unwrap();
        assert_eq!(f.entries.len(), 1);
        assert_eq!(f.entries[0].reason, "My router restarts every night, so these are expected");
        assert!(f.remove(0) && !f.remove(0));
    }

    #[test]
    fn the_file_round_trips_and_a_damaged_file_reads_as_empty() {
        let mut f = Feedback::parse("");
        f.add(&finding("svc.disabled"), "I turned that off on purpose", 1_800_000_000).unwrap();
        assert_eq!(Feedback::parse(&f.to_json()), f);
        for bad in ["", "not json", r#"{"format":"other","version":1,"entries":[]}"#, r#"{"format":"pcopti.feedback","version":9,"entries":[]}"#] {
            assert!(Feedback::parse(bad).entries.is_empty(), "{bad}");
        }
    }

    #[test]
    fn the_export_holds_no_names_or_addresses_and_counts_each_rule() {
        let mut f = Feedback::parse("");
        f.add(&finding("wifi.driver-drops"), "LOUIS-PC is my work laptop at 10.0.0.5", 1_800_000_000).unwrap();
        f.add(&finding("wifi.driver-drops"), "second reason", 1_800_000_000).unwrap();
        f.add(&finding("svc.disabled"), "on purpose", 1_800_000_000).unwrap();
        let text = f.export_json("0.9.0", &["Louis".to_string(), "LOUIS-PC".to_string()]);
        for gone in ["Louis", "LOUIS-PC", "10.0.0.5", "192.168.0.9"] {
            assert!(!text.to_lowercase().contains(&gone.to_lowercase()), "{gone} survived: {text}");
        }
        let v: serde_json::Value = serde_json::from_str(&text).unwrap();
        assert_eq!(v["reportedWrongByRule"]["wifi.driver-drops"], 2);
        assert_eq!(v["reportedWrongByRule"]["svc.disabled"], 1);
        assert_eq!(v["entries"].as_array().unwrap().len(), 3);
    }
}
