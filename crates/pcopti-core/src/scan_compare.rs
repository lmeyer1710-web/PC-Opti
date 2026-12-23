//! "What changed between two scans?": the findings of two saved scans side by side.
//!
//! A finding is **new** when only the later scan has it, **resolved** when only the earlier scan had it, and
//! **changed** when both have it but with a different amount of evidence behind it (for example 2 crash records
//! then, 5 now). Evidence records are numbered newest first, so the numbers shift between scans; only the count
//! is compared, never the numbering.
//!
//! Honest limits, carried in the result:
//! - A scan saved before findings were kept has no list. The result says `unknown`, never "no findings".
//! - "No longer found" means the rule did not fire in the later scan. It does not prove the cause is gone:
//!   a check that could not be read also fires nothing, which the scan report lists as "not checked".
//! - Titles are our fixed text; nothing from the PC is put into them.
//!
//! Read-only: nothing here touches the PC or any file.

use crate::history::Snapshot;
use crate::scan::finding_title;
use serde::Serialize;

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Item {
    pub id: String,
    pub title: &'static str,
    /// How many evidence records the earlier / later scan had. 0 where the scan did not have the finding.
    pub was: usize,
    pub now: usize,
}

#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Comparison {
    pub earlier: String,
    pub later: String,
    /// True when one of the scans did not keep its findings; the lists are empty then.
    pub unknown: bool,
    pub new: Vec<Item>,
    pub resolved: Vec<Item>,
    pub changed: Vec<Item>,
    /// Findings present in both scans with the same amount of evidence.
    pub same: usize,
}

impl Comparison {
    pub fn text(&self) -> String {
        if self.unknown {
            return "One of these scans was saved before findings were kept, so they can't be compared.".into();
        }
        if self.new.is_empty() && self.resolved.is_empty() && self.changed.is_empty() {
            return "No difference in findings between these two scans.".into();
        }
        format!("{} new, {} no longer found, {} changed.", self.new.len(), self.resolved.len(), self.changed.len())
    }
}

/// Compares two saved scans. `earlier` and `later` are given in that time order by the caller.
pub fn compare(earlier: &Snapshot, later: &Snapshot) -> Comparison {
    let mut out = Comparison { earlier: earlier.taken_at.clone(), later: later.taken_at.clone(), ..Default::default() };
    if !earlier.findings_saved || !later.findings_saved {
        out.unknown = true;
        return out;
    }
    let ids: std::collections::BTreeSet<&String> = earlier.findings.keys().chain(later.findings.keys()).collect();
    for id in ids {
        let (was, now) = (earlier.findings.get(id), later.findings.get(id));
        let item = |w: usize, n: usize| Item { id: id.clone(), title: finding_title(id), was: w, now: n };
        match (was, now) {
            (None, Some(n)) => out.new.push(item(0, n.len())),
            (Some(w), None) => out.resolved.push(item(w.len(), 0)),
            (Some(w), Some(n)) if w.len() != n.len() => out.changed.push(item(w.len(), n.len())),
            (Some(_), Some(_)) => out.same += 1,
            (None, None) => {}
        }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::collections::BTreeMap;

    fn snap(at: &str, f: Option<&[(&str, usize)]>) -> Snapshot {
        let findings: BTreeMap<String, Vec<String>> = f
            .unwrap_or(&[])
            .iter()
            .map(|(r, n)| (r.to_string(), (0..*n).map(|i| format!("x@{i}")).collect()))
            .collect();
        Snapshot { taken_at: at.into(), facts: BTreeMap::new(), fine: false, findings, findings_saved: f.is_some() }
    }

    #[test]
    fn new_resolved_changed_and_same_are_told_apart() {
        let a = snap("2026-12-20 10:00:00", Some(&[("crash.bugcheck", 2), ("gpu.hang", 1), ("wifi.driver-drops", 3)]));
        let b = snap("2026-12-21 10:00:00", Some(&[("crash.bugcheck", 5), ("disk.errors", 1), ("wifi.driver-drops", 3)]));
        let c = compare(&a, &b);
        assert!(!c.unknown);
        assert_eq!(c.new.iter().map(|i| i.id.as_str()).collect::<Vec<_>>(), ["disk.errors"]);
        assert_eq!(c.resolved.iter().map(|i| i.id.as_str()).collect::<Vec<_>>(), ["gpu.hang"]);
        assert_eq!((c.changed[0].id.as_str(), c.changed[0].was, c.changed[0].now), ("crash.bugcheck", 2, 5));
        assert_eq!(c.same, 1);
        assert_eq!(c.text(), "1 new, 1 no longer found, 1 changed.");
    }

    #[test]
    fn a_scan_without_saved_findings_is_unknown_not_empty() {
        let old = snap("2026-12-19 10:00:00", None);
        let b = snap("2026-12-21 10:00:00", Some(&[("crash.bugcheck", 1)]));
        for c in [compare(&old, &b), compare(&b, &old)] {
            assert!(c.unknown);
            assert!(c.new.is_empty() && c.resolved.is_empty());
            assert!(c.text().contains("can't be compared"));
        }
    }

    #[test]
    fn two_clean_scans_say_no_difference() {
        let a = snap("2026-12-20 10:00:00", Some(&[]));
        let b = snap("2026-12-21 10:00:00", Some(&[]));
        let c = compare(&a, &b);
        assert!(!c.unknown);
        assert_eq!(c.text(), "No difference in findings between these two scans.");
    }

    #[test]
    fn shifted_record_numbers_are_not_a_change() {
        let mut a = snap("2026-12-20 10:00:00", Some(&[]));
        a.findings.insert("crash.bugcheck".into(), vec!["a@0".into(), "a@1".into()]);
        let mut b = snap("2026-12-21 10:00:00", Some(&[]));
        b.findings.insert("crash.bugcheck".into(), vec!["a@3".into(), "a@4".into()]);
        let c = compare(&a, &b);
        assert!(c.changed.is_empty());
        assert_eq!(c.same, 1);
    }
}
