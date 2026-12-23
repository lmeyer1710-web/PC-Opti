//! The known-issue list as the scan report shows it: the entries that match this PC, worded as "reported",
//! plus a count of how many entries could not be checked. Local only; nothing is sent anywhere and Lathe changes
//! nothing because of an entry.
//!
//! Entries that did not match, or that the PC already has the fix for, are not shown. An entry past its expiry is
//! shown as "may be out of date" and sorted after current ones.

use super::fact::Facts;
use super::known_issues::{evaluate, IssueFile, Status};
use serde::Serialize;

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct KnownSource {
    pub title: String,
    pub url: String,
    pub date: String,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct KnownIssueView {
    pub id: String,
    pub title: String,
    pub summary: String,
    pub advice: Vec<String>,
    pub severity: String,
    pub source: KnownSource,
    /// "YYYY-MM-DD".
    pub expires: String,
    /// True when the entry is past its expiry date.
    pub may_be_out_of_date: bool,
    /// The newest release or notes version in which the source still listed it.
    pub last_seen_in: String,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct KnownReport {
    /// Date the list was last checked, "YYYY-MM-DD".
    pub checked_on: String,
    pub items: Vec<KnownIssueView>,
    /// How many entries could not be checked because a fact they need was not read. They are not "no".
    pub not_checked: usize,
}

pub fn known_report(list: &IssueFile, facts: &Facts) -> KnownReport {
    let mut items = Vec::new();
    let mut not_checked = 0;
    for r in evaluate(list, facts) {
        let may_be_out_of_date = match r.status {
            Status::Reported => false,
            Status::MaybeOutOfDate => true,
            Status::NotChecked => {
                not_checked += 1;
                continue;
            }
            Status::NotMatched | Status::Fixed => continue,
        };
        let i = r.issue;
        items.push(KnownIssueView {
            id: i.id.clone(),
            title: i.title.clone(),
            summary: i.summary.clone(),
            advice: i.advice.clone(),
            severity: i.severity.clone(),
            source: KnownSource { title: i.source.title.clone(), url: i.source.url.clone(), date: i.source.date.clone() },
            expires: i.expires.clone(),
            may_be_out_of_date,
            last_seen_in: i.last_seen_in.clone(),
        });
    }
    items.sort_by(|a, b| a.may_be_out_of_date.cmp(&b.may_be_out_of_date).then(a.id.cmp(&b.id)));
    KnownReport { checked_on: list.checked_on.clone(), items, not_checked }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::scan::known_issues::{parse, shipped};
    use crate::scan::{parse_time, FactFile};

    fn facts(json: &str) -> FactFile {
        serde_json::from_str(&format!(r#"{{"format":"pcopti.facts","version":1,"facts":[{json}]}}"#)).unwrap()
    }

    fn text(id: &str, v: &str) -> String {
        format!(r#"{{"id":"{id}","value":"{v}","state":"ok","readAt":"2026-12-22T12:00:00Z"}}"#)
    }

    fn list(expires: &str) -> IssueFile {
        parse(&format!(
            r#"{{"format":"pcopti.known-issues","version":1,"checkedOn":"2026-12-22","issues":[{{
              "id":"t.one","title":"Reported: test","summary":"People reported a thing.",
              "when":{{"fact":"sys.windows.build","op":"eq","value":"1.2"}},
              "severity":"info","advice":["Lathe changes nothing here."],
              "source":{{"title":"Src","url":"https://example.com/x","date":"2026-12-01"}},
              "expires":"{expires}","lastSeenIn":"KB1"}}]}}"#
        ))
        .unwrap()
    }

    const NOW: &str = "2026-12-22T12:00:00Z";

    fn run(l: &IssueFile, f: &FactFile) -> KnownReport {
        known_report(l, &Facts::new(f, parse_time(NOW).unwrap()))
    }

    #[test]
    fn a_match_is_listed_with_its_source_and_expiry() {
        let r = run(&list("2027-03-01"), &facts(&text("sys.windows.build", "1.2")));
        assert_eq!(r.items.len(), 1);
        assert!(!r.items[0].may_be_out_of_date);
        assert_eq!(r.items[0].source.url, "https://example.com/x");
        assert_eq!(r.items[0].expires, "2027-03-01");
        assert_eq!(r.checked_on, "2026-12-22");
    }

    #[test]
    fn an_expired_match_is_marked_may_be_out_of_date_and_sorts_last() {
        let r = run(&list("2026-12-01"), &facts(&text("sys.windows.build", "1.2")));
        assert!(r.items[0].may_be_out_of_date);
    }

    #[test]
    fn no_match_shows_nothing_and_an_unread_fact_counts_as_not_checked() {
        let none = run(&list("2027-03-01"), &facts(&text("sys.windows.build", "9.9")));
        assert!(none.items.is_empty() && none.not_checked == 0);
        let unread = run(&list("2027-03-01"), &facts(r#"{"id":"sys.windows.build","value":null,"state":"denied"}"#));
        assert!(unread.items.is_empty());
        assert_eq!(unread.not_checked, 1);
    }

    #[test]
    fn the_shipped_list_on_a_pc_with_nothing_matching_shows_nothing_alarming() {
        let l = shipped().unwrap();
        let r = run(&l, &facts(&text("sys.windows.build", "26100.1")));
        assert!(r.items.is_empty());
    }

    #[test]
    fn the_shipped_kb_entry_is_listed_for_its_build_and_worded_as_reported() {
        let l = shipped().unwrap();
        let f = facts(&format!("{},{}", text("sys.windows.build", "26200.7623"), text("sys.gpu.name#gpu-1", "NVIDIA GeForce RTX 4070")));
        let r = run(&l, &f);
        let e = r.items.iter().find(|i| i.id == "windows.kb5074109-geforce").expect("listed");
        assert!(e.title.starts_with("Reported:"));
        assert!(e.advice.iter().any(|a| a.contains("Lathe changes nothing")));
    }
}
