//! "What's new since your last scan": one short list for Home, built only from data Lathe already keeps:
//! the alerts that appeared, the changes found between scans (Windows, BIOS and driver changes), and the
//! settings Lathe changed or put back. Nothing new is read from the PC.

use serde::Serialize;

use crate::history::{timeline, History, Kind};
use crate::journal::Journal;

/// Most items the strip shows. The rest are counted in `more`.
pub const MAX_ITEMS: usize = 8;

/// An alert, as far as this list needs to know it.
#[derive(Clone, Debug)]
pub struct AlertNote {
    pub title: String,
    pub text: String,
    /// Seconds since 1970 when the alert first appeared.
    pub first_seen: i64,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Item {
    /// "alert", "windows", "bios", "driver", "ourChange" or "ourRevert".
    pub kind: &'static str,
    pub title: String,
    pub detail: String,
    /// Local time "YYYY-MM-DD HH:MM:SS" for changes; empty for an alert, whose time is epoch seconds in `at_epoch`.
    pub at: String,
    pub at_epoch: Option<i64>,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Strip {
    /// The scan the list counts from, "YYYY-MM-DD HH:MM:SS", or None when there is no earlier scan.
    pub since: Option<String>,
    pub items: Vec<Item>,
    /// How many more there were than `MAX_ITEMS`.
    pub more: usize,
    /// What to show when the list is empty.
    pub empty: String,
}

fn kind_name(k: Kind) -> &'static str {
    match k {
        Kind::Windows => "windows",
        Kind::Bios => "bios",
        Kind::GraphicsDriver | Kind::WifiDriver => "driver",
        Kind::OurChange => "ourChange",
        Kind::OurRevert => "ourRevert",
    }
}

/// Builds the list. `since_local` is the earlier scan's local time and `since_epoch` the same moment in
/// seconds; alerts are compared by the second, changes by the first. With no earlier scan there is nothing to
/// compare with, so the list says so instead of listing everything as new.
pub fn compose(history: &History, journal: &Journal, alerts: &[AlertNote], since: Option<(&str, i64)>) -> Strip {
    let Some((since_local, since_epoch)) = since else {
        return Strip { since: None, items: vec![], more: 0, empty: "This is the first scan, so there is nothing to compare with yet.".into() };
    };
    let mut items: Vec<Item> = Vec::new();
    for e in timeline(history, journal) {
        // `>` and not `>=`: the earlier scan's own entries were already shown last time.
        if e.at.as_str() > since_local {
            items.push(Item { kind: kind_name(e.kind), title: e.title, detail: e.detail, at: e.at, at_epoch: None });
        }
    }
    for a in alerts.iter().filter(|a| a.first_seen > since_epoch) {
        items.push(Item { kind: "alert", title: a.title.clone(), detail: a.text.clone(), at: String::new(), at_epoch: Some(a.first_seen) });
    }
    // Alerts first (they ask to be looked at), then changes newest first.
    items.sort_by(|a, b| (a.kind != "alert").cmp(&(b.kind != "alert")).then(b.at.cmp(&a.at)).then(b.at_epoch.cmp(&a.at_epoch)));
    let more = items.len().saturating_sub(MAX_ITEMS);
    items.truncate(MAX_ITEMS);
    Strip { since: Some(since_local.to_string()), items, more, empty: "No changes found since your last scan.".into() }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::history::Snapshot;
    use crate::journal::JournalEntry;
    use crate::registry::{Hive, RegValue};
    use std::collections::BTreeMap;

    fn snap(at: &str, build: &str, gpu: &str) -> Snapshot {
        let mut facts = BTreeMap::new();
        facts.insert("sys.windows.build".to_string(), build.to_string());
        facts.insert("sys.gpu.driver_version#gpu-1".to_string(), gpu.to_string());
        Snapshot { taken_at: at.into(), facts, fine: false, findings: Default::default(), findings_saved: false }
    }
    fn history(snaps: Vec<Snapshot>) -> History {
        History { snapshots: snaps }
    }
    fn entry(time: &str, reverted: bool) -> JournalEntry {
        JournalEntry {
            id: format!("e-{time}"),
            time: time.into(),
            tweak_id: "dvr".into(),
            hive: Hive::Hkcu,
            path: "p".into(),
            name: "n".into(),
            before: Some(RegValue::Dword(1)),
            after: RegValue::Dword(0),
            reverted,
            pending: false,
        }
    }
    const S: Option<(&str, i64)> = Some(("2026-12-20 10:00:00", 1000));

    #[test]
    fn the_first_scan_has_nothing_to_compare_with() {
        let s = compose(&history(vec![snap("2026-12-22 10:00:00", "26100.1", "1")]), &Journal::default(), &[], None);
        assert!(s.items.is_empty() && s.since.is_none());
        assert!(s.empty.contains("first scan"));
    }

    #[test]
    fn a_driver_change_after_the_earlier_scan_is_listed_and_older_ones_are_not() {
        let h = history(vec![
            snap("2026-12-22 10:00:00", "26100.2", "2"),
            snap("2026-12-20 10:00:00", "26100.2", "1"),
            snap("2026-12-18 10:00:00", "26100.1", "1"),
        ]);
        let s = compose(&h, &Journal::default(), &[], S);
        assert_eq!(s.items.len(), 1, "{:?}", s.items);
        assert_eq!((s.items[0].kind, s.items[0].title.as_str()), ("driver", "Graphics driver changed"));
        assert_eq!(s.items[0].detail, "1 to 2");
    }

    #[test]
    fn lathes_own_changes_and_put_backs_are_listed_with_their_kind() {
        let j = Journal { entries: vec![entry("2026-12-21 09:00:00", true), entry("2026-12-21 08:00:00", false), entry("2026-12-19 08:00:00", false)] };
        let s = compose(&history(vec![]), &j, &[], S);
        let kinds: Vec<_> = s.items.iter().map(|i| i.kind).collect();
        assert_eq!(kinds, ["ourRevert", "ourChange"]);
    }

    #[test]
    fn new_alerts_come_first_and_old_ones_are_left_out() {
        let j = Journal { entries: vec![entry("2026-12-21 08:00:00", false)] };
        let alerts = [
            AlertNote { title: "Drive health".into(), text: "t".into(), first_seen: 2000 },
            AlertNote { title: "Old".into(), text: "t".into(), first_seen: 1000 },
        ];
        let s = compose(&history(vec![]), &j, &alerts, S);
        assert_eq!(s.items[0].kind, "alert");
        assert_eq!(s.items[0].title, "Drive health");
        assert_eq!(s.items.len(), 2);
    }

    #[test]
    fn nothing_new_says_so_and_a_long_list_is_cut_and_counted() {
        let s = compose(&history(vec![]), &Journal::default(), &[], S);
        assert!(s.items.is_empty());
        assert_eq!(s.empty, "No changes found since your last scan.");
        let many: Vec<_> = (0..11).map(|i| AlertNote { title: format!("a{i}"), text: String::new(), first_seen: 2000 + i }).collect();
        let s = compose(&history(vec![]), &Journal::default(), &many, S);
        assert_eq!((s.items.len(), s.more), (MAX_ITEMS, 3));
    }
}
