//! "Ignore this": the person says a finding does not matter to them, with a reason and an optional date to look
//! again. An ignored finding is never hidden silently: it moves to its own list with the reason and the dates, and
//! it comes back into the findings on its own when the evidence gets worse, when the revisit date arrives, or when
//! it is more severe than it was.
//!
//! The list is a small local file (`pcopti.ignored`, version 1). A damaged file reads as an empty list, so a
//! broken file can never hide a finding.

use super::view::FindingView;
use super::{parse_time, Time};
use serde::{Deserialize, Serialize};

pub const MAX_REASON: usize = 200;
/// A revisit date further out than this is refused: an ignore should not last forever by accident.
pub const MAX_REVISIT_DAYS: i64 = 366;

#[derive(Serialize, Deserialize, Clone, Debug, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct Ignored {
    /// The finding's rule id, such as `wifi.driver-drops`.
    pub id: String,
    pub reason: String,
    /// `YYYY-MM-DD`.
    pub ignored_on: String,
    pub revisit_on: Option<String>,
    /// What the finding looked like when it was ignored: how serious, and how much evidence.
    pub severity: String,
    pub evidence: usize,
}

#[derive(Serialize, Deserialize, Clone, Debug, Default, PartialEq, Eq)]
pub struct IgnoreList {
    pub format: String,
    pub version: u32,
    pub entries: Vec<Ignored>,
}

/// An ignored finding, for the "Ignored" list on the screen.
#[derive(Serialize, Clone, Debug, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct IgnoredView {
    pub id: String,
    pub title: String,
    pub reason: String,
    pub ignored_on: String,
    pub revisit_on: Option<String>,
}

/// A finding that was ignored and is back, with the plain reason it is back.
#[derive(Serialize, Clone, Debug, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct ReappearedView {
    pub id: String,
    pub ignored_on: String,
    pub why: &'static str,
}

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Applied {
    pub ignored: Vec<IgnoredView>,
    pub reappeared: Vec<ReappearedView>,
}

fn rank(severity: &str) -> u8 {
    match severity {
        "problem" => 3,
        "warn" => 2,
        _ => 1,
    }
}

/// Today's date from the scan time.
fn day(now: Time) -> String {
    super::fmt_time(now)[..10].to_string()
}

fn valid_date(d: &str) -> Option<Time> {
    let ok = d.len() == 10 && d.bytes().enumerate().all(|(i, b)| if i == 4 || i == 7 { b == b'-' } else { b.is_ascii_digit() });
    if !ok {
        return None;
    }
    parse_time(&format!("{d}T00:00:00Z"))
}

impl IgnoreList {
    pub fn new() -> IgnoreList {
        IgnoreList { format: "pcopti.ignored".into(), version: 1, entries: vec![] }
    }

    /// A damaged, unknown or newer file is an empty list: it never hides anything.
    pub fn parse(text: &str) -> IgnoreList {
        match serde_json::from_str::<IgnoreList>(text) {
            Ok(l) if l.format == "pcopti.ignored" && l.version == 1 => l,
            _ => IgnoreList::new(),
        }
    }

    pub fn to_json(&self) -> String {
        serde_json::to_string_pretty(self).expect("plain data serialises")
    }

    /// Adds or replaces the entry for a finding. The caller passes what the finding looks like now.
    pub fn ignore(&mut self, finding: &FindingView, reason: &str, revisit_on: Option<&str>, now: Time) -> Result<(), String> {
        let reason: String = reason.split_whitespace().collect::<Vec<_>>().join(" ");
        if reason.is_empty() {
            return Err("Say why you are ignoring it, in a few words, so you can find out later.".into());
        }
        if reason.chars().count() > MAX_REASON {
            return Err(format!("Keep the reason under {MAX_REASON} characters."));
        }
        if reason.chars().any(char::is_control) {
            return Err("The reason has a character that cannot be saved.".into());
        }
        let revisit = match revisit_on.map(str::trim).filter(|d| !d.is_empty()) {
            None => None,
            Some(d) => {
                let t = valid_date(d).ok_or("The date to look again must look like 2027-01-31.")?;
                if t <= now {
                    return Err("The date to look again must be in the future.".into());
                }
                if t - now > MAX_REVISIT_DAYS * 86_400 {
                    return Err("Pick a date within a year; Lathe will ask again then.".into());
                }
                Some(d.to_string())
            }
        };
        self.entries.retain(|e| e.id != finding.id);
        self.entries.push(Ignored { id: finding.id.clone(), reason, ignored_on: day(now), revisit_on: revisit, severity: finding.severity.to_string(), evidence: finding.evidence.len() });
        Ok(())
    }

    /// Stops ignoring a finding. Returns whether it was on the list.
    pub fn unignore(&mut self, id: &str) -> bool {
        let before = self.entries.len();
        self.entries.retain(|e| e.id != id);
        self.entries.len() != before
    }

    /// Takes the ignored findings out of `findings` and returns them for their own list. A finding that was
    /// ignored but is worse than before, or whose revisit date has come, stays in `findings` and is named in
    /// `reappeared`. Everything not on the list is left as it is.
    pub fn apply(&self, findings: &mut Vec<FindingView>, now: Time) -> Applied {
        let mut out = Applied::default();
        let today = day(now);
        findings.retain(|f| {
            let Some(e) = self.entries.iter().find(|e| e.id == f.id) else { return true };
            let why = if rank(f.severity) > rank(&e.severity) {
                Some("it is more serious than when you ignored it")
            } else if f.evidence.len() > e.evidence {
                Some("there is more evidence than when you ignored it")
            } else if e.revisit_on.as_deref().is_some_and(|d| d <= today.as_str()) {
                Some("the date you chose to look again has come")
            } else {
                None
            };
            match why {
                Some(why) => {
                    out.reappeared.push(ReappearedView { id: f.id.clone(), ignored_on: e.ignored_on.clone(), why });
                    true
                }
                None => {
                    out.ignored.push(IgnoredView { id: f.id.clone(), title: f.title.to_string(), reason: e.reason.clone(), ignored_on: e.ignored_on.clone(), revisit_on: e.revisit_on.clone() });
                    false
                }
            }
        });
        out
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn finding(id: &str, severity: &'static str, evidence: usize) -> FindingView {
        FindingView { id: id.into(), area: "Network", severity, title: "A finding", line: "l", why: "w", evidence: (0..evidence).map(|i| format!("e{i}")).collect(), handling: "manual", state: "open", changes: vec![], restart: false, work: crate::scan::view::WorkView { rule: id.into(), trigger: "", evidence_tier: "", facts: vec![] } }
    }

    const NOW: Time = 1_797_000_000; // 2026-12-11 or so; only relative dates matter

    #[test]
    fn an_ignored_finding_leaves_the_findings_and_is_listed_with_its_reason() {
        let mut l = IgnoreList::new();
        l.ignore(&finding("a", "warn", 2), "  my router is old   and I know  ", None, NOW).unwrap();
        let mut fs = vec![finding("a", "warn", 2), finding("b", "warn", 1)];
        let a = l.apply(&mut fs, NOW + 86_400);
        assert_eq!(fs.iter().map(|f| f.id.as_str()).collect::<Vec<_>>(), vec!["b"], "only the other finding is shown");
        assert_eq!(a.ignored.len(), 1);
        assert_eq!(a.ignored[0].reason, "my router is old and I know");
        assert!(a.reappeared.is_empty());
    }

    #[test]
    fn it_comes_back_when_the_evidence_or_the_severity_gets_worse() {
        let mut l = IgnoreList::new();
        l.ignore(&finding("a", "warn", 2), "fine for now", None, NOW).unwrap();
        let mut more = vec![finding("a", "warn", 3)];
        let a = l.apply(&mut more, NOW);
        assert_eq!((more.len(), a.reappeared[0].why), (1, "there is more evidence than when you ignored it"));
        let mut worse = vec![finding("a", "problem", 2)];
        let a = l.apply(&mut worse, NOW);
        assert_eq!((worse.len(), a.reappeared[0].why), (1, "it is more serious than when you ignored it"));
        // The same or milder stays ignored.
        let mut same = vec![finding("a", "info", 1)];
        l.apply(&mut same, NOW);
        assert!(same.is_empty());
    }

    #[test]
    fn it_comes_back_on_the_revisit_date() {
        let mut l = IgnoreList::new();
        l.ignore(&finding("a", "warn", 1), "wait for the new driver", Some("2026-12-20"), NOW).unwrap();
        let mut early = vec![finding("a", "warn", 1)];
        l.apply(&mut early, NOW + 86_400);
        assert!(early.is_empty());
        let mut due = vec![finding("a", "warn", 1)];
        let a = l.apply(&mut due, NOW + 15 * 86_400);
        assert_eq!(due.len(), 1);
        assert_eq!(a.reappeared[0].why, "the date you chose to look again has come");
    }

    #[test]
    fn a_reason_is_required_and_the_date_is_checked() {
        let mut l = IgnoreList::new();
        let f = finding("a", "warn", 1);
        assert!(l.ignore(&f, "   ", None, NOW).is_err());
        assert!(l.ignore(&f, &"x".repeat(MAX_REASON + 1), None, NOW).is_err());
        assert!(l.ignore(&f, "ok\u{7}", None, NOW).is_err());
        assert!(l.ignore(&f, "ok", Some("next week"), NOW).is_err());
        assert!(l.ignore(&f, "ok", Some("2020-01-01"), NOW).is_err(), "in the past");
        assert!(l.ignore(&f, "ok", Some("2030-01-01"), NOW).is_err(), "more than a year out");
        assert!(l.entries.is_empty());
        l.ignore(&f, "ok", Some("2026-12-30"), NOW).unwrap();
        assert_eq!(l.entries.len(), 1);
        // Ignoring again replaces, it does not stack.
        l.ignore(&f, "different reason", None, NOW).unwrap();
        assert_eq!((l.entries.len(), l.entries[0].reason.as_str()), (1, "different reason"));
    }

    #[test]
    fn a_damaged_or_foreign_file_reads_as_nothing_ignored_and_unignore_works() {
        for bad in ["", "{{{", "[]", r#"{"format":"other","version":1,"entries":[]}"#, r#"{"format":"pcopti.ignored","version":2,"entries":[]}"#] {
            assert!(IgnoreList::parse(bad).entries.is_empty(), "{bad}");
        }
        let mut l = IgnoreList::new();
        l.ignore(&finding("a", "warn", 1), "r", None, NOW).unwrap();
        let again = IgnoreList::parse(&l.to_json());
        assert_eq!(again, l);
        let mut l = again;
        assert!(l.unignore("a") && !l.unignore("a"));
        let mut fs = vec![finding("a", "warn", 1)];
        l.apply(&mut fs, NOW);
        assert_eq!(fs.len(), 1, "no longer ignored");
    }
}
