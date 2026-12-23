//! The alerts list for Home. Alerts come from real findings only (a scan finding with evidence),
//! are kept until the finding goes away, and can be dismissed or snoozed. Dismissed and cleared
//! alerts stay in a short history. Nothing here shows a pop-up: `may_notify` is false while a game runs,
//! and the count is the number of alerts that are shown, never more.

use serde::{Deserialize, Serialize};
use std::path::Path;

pub type Time = i64;
const HISTORY_KEEP: usize = 100;
/// Snooze lengths the screen offers, in hours. Anything else is refused.
pub const SNOOZE_HOURS: [i64; 3] = [1, 24, 168];

/// What a check or scan found, as the alerts list receives it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Candidate {
    /// Stable id of the finding (for example the scan rule id). The same finding always has the same key.
    pub key: String,
    pub source: String,
    pub title: String,
    pub text: String,
    /// "problem" or "warn", the two levels the scan gives findings. Anything else is not alert-worthy.
    pub severity: String,
    /// How many pieces of evidence the finding has. An alert needs at least one.
    pub evidence: usize,
    /// Ids of the facts behind the finding. A scan that could not read them cannot say the problem is gone.
    pub facts: Vec<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Alert {
    pub key: String,
    pub source: String,
    pub title: String,
    pub text: String,
    pub severity: String,
    pub first_seen: Time,
    /// The facts the finding rested on, so a later scan that could not read them does not clear it.
    #[serde(default)]
    pub facts: Vec<String>,
    /// Hidden until this time, when snoozed.
    #[serde(default)]
    pub snoozed_until: Option<Time>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Past {
    pub alert: Alert,
    /// "dismissed" (the person closed it) or "cleared" (the finding went away).
    pub how: String,
    pub at: Time,
}

#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AlertStore {
    #[serde(default)]
    pub active: Vec<Alert>,
    #[serde(default)]
    pub history: Vec<Past>,
    /// Dismissed findings that are still being found; they stay out of the list.
    #[serde(default)]
    pub suppressed: Vec<String>,
}

fn alert_worthy(c: &Candidate) -> bool {
    c.evidence >= 1 && !c.key.is_empty() && !c.title.is_empty() && matches!(c.severity.as_str(), "problem" | "warn")
}

impl AlertStore {
    /// Reads the store. A missing file is an empty store; a damaged one is an error, never silently emptied.
    pub fn load(path: &Path) -> Result<Self, String> {
        match std::fs::read_to_string(path) {
            Ok(t) => serde_json::from_str(&t).map_err(|e| format!("The alerts list could not be read ({e}); it was left as it is")),
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(Self::default()),
            Err(e) => Err(format!("The alerts list could not be read ({e}); it was left as it is")),
        }
    }

    pub fn save(&self, path: &Path) -> Result<(), String> {
        if let Some(dir) = path.parent() {
            std::fs::create_dir_all(dir).map_err(|e| e.to_string())?;
        }
        let tmp = path.with_extension("json.tmp");
        std::fs::write(&tmp, serde_json::to_string_pretty(self).map_err(|e| e.to_string())?).map_err(|e| e.to_string())?;
        std::fs::rename(&tmp, path).map_err(|e| e.to_string())
    }

    fn remember(&mut self, alert: Alert, how: &str, at: Time) {
        self.history.insert(0, Past { alert, how: how.into(), at });
        self.history.truncate(HISTORY_KEEP);
    }

    /// Brings the list in line with what the latest scan found. Findings already listed keep their
    /// snooze and first-seen time; ones that are gone move to the history as "cleared"; new ones are added.
    /// A finding the person dismissed stays out while it keeps being found; once a scan no longer
    /// finds it, it may alert again if it comes back.
    ///
    /// `was_read` says whether a fact was actually read in this scan. An alert that is absent is
    /// cleared only if every fact it rested on was read and still did not fire it; if any was not
    /// read (a denied or skipped section), the alert stays, because the scan cannot say it is gone.
    pub fn sync(&mut self, found: &[Candidate], was_read: &dyn Fn(&str) -> bool, now: Time) {
        let found: Vec<&Candidate> = found.iter().filter(|c| alert_worthy(c)).collect();
        let absent = |a: &Alert| !found.iter().any(|c| c.key == a.key);
        let gone: Vec<Alert> = self.active.iter().filter(|a| absent(a) && a.facts.iter().all(|f| was_read(f))).cloned().collect();
        self.active.retain(|a| !(absent(a) && a.facts.iter().all(|f| was_read(f))));
        for a in gone {
            self.remember(a, "cleared", now);
        }
        // A dismissed finding that was not looked at this time stays dismissed.
        let keep: Vec<String> = self.suppressed.iter().filter(|k| found.iter().any(|c| &c.key == *k) || self.dismissed_facts_unread(k, was_read)).cloned().collect();
        self.suppressed = keep;
        for c in found {
            if let Some(a) = self.active.iter_mut().find(|a| a.key == c.key) {
                // Still found: keep when it was first seen and the snooze, but show this version's wording and level.
                (a.title, a.text, a.severity, a.facts) = (c.title.clone(), c.text.clone(), c.severity.clone(), c.facts.clone());
                continue;
            }
            if self.suppressed.contains(&c.key) {
                continue;
            }
            self.active.push(Alert { key: c.key.clone(), source: c.source.clone(), title: c.title.clone(), text: c.text.clone(), severity: c.severity.clone(), facts: c.facts.clone(), first_seen: now, snoozed_until: None });
        }
    }

    fn dismissed_facts_unread(&self, key: &str, was_read: &dyn Fn(&str) -> bool) -> bool {
        self.history.iter().find(|p| p.how == "dismissed" && p.alert.key == key).is_some_and(|p| !p.alert.facts.iter().all(|f| was_read(f)))
    }

    /// The person closes an alert. It goes to the history and stays out while the finding persists.
    pub fn dismiss(&mut self, key: &str, now: Time) -> bool {
        let Some(i) = self.active.iter().position(|a| a.key == key) else { return false };
        let a = self.active.remove(i);
        if !self.suppressed.iter().any(|k| k == key) {
            self.suppressed.push(key.to_string());
        }
        self.remember(a, "dismissed", now);
        true
    }

    /// Hides an alert for 1 hour, 1 day or 7 days. Other lengths are refused.
    pub fn snooze(&mut self, key: &str, hours: i64, now: Time) -> Result<(), String> {
        if !SNOOZE_HOURS.contains(&hours) {
            return Err("Choose 1 hour, 1 day or 7 days.".into());
        }
        let a = self.active.iter_mut().find(|a| a.key == key).ok_or("That alert is no longer in the list.")?;
        a.snoozed_until = Some(now + hours * 3600);
        Ok(())
    }

    /// The alerts to show now: not snoozed, most serious first, then oldest first.
    pub fn visible(&self, now: Time) -> Vec<&Alert> {
        let mut v: Vec<&Alert> = self.active.iter().filter(|a| a.snoozed_until.map_or(true, |t| t <= now)).collect();
        v.sort_by_key(|a| (a.severity != "problem", a.first_seen));
        v
    }

    /// The number the badge shows: exactly the alerts that are visible.
    pub fn count(&self, now: Time) -> usize {
        self.visible(now).len()
    }
}

/// The scan's findings as alert candidates. Only findings still open count: one the scan has just fixed is not
/// an alert (and an alert already listed for it is cleared by the sync, if its facts were read).
pub fn candidates_from_scan(findings: &[crate::scan::FindingView], report: &crate::scan::Report) -> Vec<Candidate> {
    let base = |id: &str| id.split('@').next().unwrap_or(id).to_string();
    findings
        .iter()
        .filter(|f| f.state == "open")
        .map(|f| {
            let facts: Vec<String> = report.findings.iter().filter(|r| r.rule == f.id).flat_map(|r| r.evidence.iter().map(|e| base(e))).collect();
            Candidate { key: f.id.clone(), source: "scan".into(), title: f.title.to_string(), text: f.line.to_string(), severity: f.severity.to_string(), evidence: f.evidence.len(), facts }
        })
        .collect()
}

/// Whether anything may interrupt the person with a notice. Never while a game runs.
pub fn may_notify(game_running: bool) -> bool {
    !game_running
}

#[cfg(test)]
mod tests {
    use super::*;

    fn all_read(_: &str) -> bool {
        true
    }

    fn c(key: &str, sev: &str, evidence: usize) -> Candidate {
        Candidate { key: key.into(), source: "scan".into(), title: format!("t-{key}"), text: "x".into(), severity: sev.into(), evidence, facts: vec![format!("fact.{key}")] }
    }

    #[test]
    fn only_findings_with_evidence_and_a_real_severity_become_alerts() {
        let mut s = AlertStore::default();
        s.sync(&[c("a", "warn", 1), c("b", "problem", 2), c("c", "warn", 0), c("d", "info", 3), c("", "warn", 1)], &all_read, 100);
        let keys: Vec<_> = s.active.iter().map(|a| a.key.as_str()).collect();
        assert_eq!(keys, ["a", "b"]);
        assert_eq!(s.count(100), 2);
    }

    #[test]
    fn a_finding_that_goes_away_is_cleared_into_the_history_and_one_that_stays_keeps_its_time() {
        let mut s = AlertStore::default();
        s.sync(&[c("a", "warn", 1), c("b", "warn", 1)], &all_read, 100);
        s.sync(&[c("a", "warn", 1)], &all_read, 200);
        assert_eq!(s.active.len(), 1);
        assert_eq!(s.active[0].first_seen, 100);
        assert_eq!((s.history[0].alert.key.as_str(), s.history[0].how.as_str(), s.history[0].at), ("b", "cleared", 200));
    }

    #[test]
    fn a_dismissed_alert_stays_out_while_found_and_may_return_after_it_went_away() {
        let mut s = AlertStore::default();
        s.sync(&[c("a", "warn", 1)], &all_read, 100);
        assert!(s.dismiss("a", 150));
        assert!(!s.dismiss("a", 151), "already gone");
        s.sync(&[c("a", "warn", 1)], &all_read, 200);
        assert_eq!(s.count(200), 0, "still found, still dismissed");
        s.sync(&[], &all_read, 300);
        s.sync(&[c("a", "warn", 1)], &all_read, 400);
        assert_eq!(s.count(400), 1, "it went away and came back, so it alerts again");
        assert_eq!(s.history[0].how, "dismissed");
    }

    #[test]
    fn a_scan_that_could_not_read_the_facts_does_not_clear_the_alert() {
        let mut s = AlertStore::default();
        s.sync(&[c("a", "warn", 1), c("b", "warn", 1)], &all_read, 100);
        // Next scan: nothing found, but a's fact was not read (denied); b's was read and no longer fires.
        s.sync(&[], &|f| f != "fact.a", 200);
        let keys: Vec<_> = s.active.iter().map(|a| a.key.as_str()).collect();
        assert_eq!(keys, ["a"], "a stays; the scan could not say it is gone");
        assert_eq!(s.history.len(), 1);
        assert_eq!(s.history[0].alert.key, "b");
        // Once a's fact is read again and does not fire, it clears.
        s.sync(&[], &all_read, 300);
        assert!(s.active.is_empty());
    }

    #[test]
    fn snooze_hides_until_its_time_and_only_known_lengths_are_accepted() {
        let mut s = AlertStore::default();
        s.sync(&[c("a", "warn", 1)], &all_read, 0);
        s.snooze("a", 1, 0).unwrap();
        assert_eq!(s.count(3599), 0);
        assert_eq!(s.count(3600), 1);
        assert!(s.snooze("a", 5, 0).is_err() && s.snooze("a", 0, 0).is_err() && s.snooze("a", -24, 0).is_err());
        assert!(s.snooze("nope", 24, 0).is_err());
        s.sync(&[c("a", "warn", 1)], &all_read, 10);
        assert_eq!(s.active[0].snoozed_until, Some(3600), "a rescan keeps the snooze");
    }

    #[test]
    fn serious_alerts_come_first_and_the_history_is_capped() {
        let mut s = AlertStore::default();
        s.sync(&[c("n", "notice", 1), c("w", "warn", 1)], &all_read, 5);
        assert_eq!(s.visible(5)[0].key, "w");
        for i in 0..150 {
            s.sync(&[c(&format!("k{i}"), "warn", 1)], &all_read, i as i64);
        }
        assert_eq!(s.history.len(), HISTORY_KEEP);
    }

    #[test]
    fn nothing_notifies_during_a_game_and_the_store_survives_a_round_trip() {
        assert!(!may_notify(true) && may_notify(false));
        let dir = std::env::temp_dir().join(format!("lathe-alerts-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let p = dir.join("alerts.json");
        assert_eq!(AlertStore::load(&p).unwrap(), AlertStore::default());
        let mut s = AlertStore::default();
        s.sync(&[c("a", "warn", 1)], &all_read, 1);
        s.dismiss("a", 2);
        s.save(&p).unwrap();
        assert_eq!(AlertStore::load(&p).unwrap(), s);
        std::fs::write(&p, "{ broken").unwrap();
        assert!(AlertStore::load(&p).is_err(), "a damaged file is an error, not an empty list");
        std::fs::remove_dir_all(&dir).unwrap();
    }
}
