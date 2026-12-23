//! How much room Lathe's own data takes, and a way to trim the oldest of it. Trimming only
//! ever removes things that no longer matter for undo: change-log lines that were already undone, and old
//! scan snapshots that are not marked "PC was fine here" (the newest one always stays). An undo record that
//! could still be used is never removed, whatever its age. The person sees the number first.

use crate::history::History;
use crate::journal::Journal;
use serde::Serialize;

/// Ages the screen offers, in days. Anything else is refused.
pub const TRIM_DAYS: [u32; 4] = [30, 90, 180, 365];

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Row {
    pub name: &'static str,
    pub label: &'static str,
    pub bytes: u64,
    /// Entries inside the file, where it has a list.
    pub items: Option<usize>,
    /// Whether "trim older than" can remove anything from it.
    pub trimmable: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Preview {
    pub days: u32,
    /// Already-undone change-log lines older than the cutoff.
    pub log_lines: usize,
    /// Old scan snapshots that would go.
    pub snapshots: usize,
    /// What stays, said in words for the confirm dialog.
    pub kept_note: &'static str,
}

pub const KEPT_NOTE: &str = "Changes you can still undo are never removed, and neither are snapshots you marked \"PC was fine here\" or the newest scan.";

/// "YYYY-MM-DD HH:MM:SS", the form the app writes local times in.
fn dated(s: &str) -> bool {
    let b = s.as_bytes();
    b.len() == 19 && b[4] == b'-' && b[7] == b'-' && b[10] == b' ' && b[13] == b':' && b[16] == b':' && b.iter().enumerate().all(|(i, c)| matches!(i, 4 | 7 | 10 | 13 | 16) || c.is_ascii_digit())
}

/// Older than the cutoff. A time that is not in the app's own form is never old: it cannot be dated, so it stays.
fn older(time: &str, cutoff: &str) -> bool {
    dated(time) && dated(cutoff) && time < cutoff
}

pub fn check_days(days: u32) -> Result<u32, String> {
    if TRIM_DAYS.contains(&days) {
        Ok(days)
    } else {
        Err("Choose 30, 90, 180 or 365 days.".into())
    }
}

fn removable(e: &crate::journal::JournalEntry, cutoff: &str) -> bool {
    e.reverted && !e.pending && older(&e.time, cutoff)
}

pub fn log_lines_to_trim(j: &Journal, cutoff: &str) -> usize {
    j.entries.iter().filter(|e| removable(e, cutoff)).count()
}

/// Removes already-undone lines older than the cutoff. Returns how many went.
pub fn trim_journal(j: &mut Journal, cutoff: &str) -> usize {
    let n = j.entries.len();
    j.entries.retain(|e| !removable(e, cutoff));
    n - j.entries.len()
}

fn snapshot_goes(h: &History, i: usize, cutoff: &str) -> bool {
    let s = &h.snapshots[i];
    i != 0 && !s.fine && older(&s.taken_at, cutoff)
}

pub fn snapshots_to_trim(h: &History, cutoff: &str) -> usize {
    (0..h.snapshots.len()).filter(|&i| snapshot_goes(h, i, cutoff)).count()
}

/// Removes old snapshots, never the newest and never one marked fine. Returns how many went.
pub fn trim_history(h: &mut History, cutoff: &str) -> usize {
    let keep: Vec<bool> = (0..h.snapshots.len()).map(|i| !snapshot_goes(h, i, cutoff)).collect();
    let n = h.snapshots.len();
    let mut it = keep.into_iter();
    h.snapshots.retain(|_| it.next().unwrap_or(true));
    n - h.snapshots.len()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::history::Snapshot;
    use crate::journal::JournalEntry;
    use crate::registry::{Hive, RegValue};
    use std::collections::BTreeMap;

    const CUT: &str = "2026-09-22 08:00:00";

    fn entry(time: &str, reverted: bool, pending: bool) -> JournalEntry {
        JournalEntry { id: time.into(), time: time.into(), tweak_id: "t".into(), hive: Hive::Hkcu, path: "p".into(), name: "n".into(), before: None, after: RegValue::Dword(1), reverted, pending }
    }
    fn snap(t: &str, fine: bool) -> Snapshot {
        Snapshot { taken_at: t.into(), facts: BTreeMap::new(), fine, findings: Default::default(), findings_saved: false }
    }

    #[test]
    fn only_old_changes_that_were_already_undone_leave_the_log() {
        let mut j = Journal {
            entries: vec![
                entry("2026-12-01 10:00:00", true, false), // new, undone: stays
                entry("2026-01-01 10:00:00", false, false), // old but still undoable: stays
                entry("2026-01-02 10:00:00", true, true),   // old, undone but pending: stays
                entry("2026-01-03 10:00:00", true, false),  // old and undone: goes
                entry("yesterday", true, false),            // cannot be dated: stays
            ],
        };
        assert_eq!(log_lines_to_trim(&j, CUT), 1);
        assert_eq!(trim_journal(&mut j, CUT), 1);
        let kept: Vec<_> = j.entries.iter().map(|e| e.time.as_str()).collect();
        assert_eq!(kept, ["2026-12-01 10:00:00", "2026-01-01 10:00:00", "2026-01-02 10:00:00", "yesterday"]);
        assert_eq!(trim_journal(&mut j, CUT), 0);
    }

    #[test]
    fn snapshots_keep_the_newest_and_every_fine_one() {
        let mut h = History { snapshots: vec![snap("2026-01-05 10:00:00", false), snap("2026-01-04 10:00:00", true), snap("2026-01-03 10:00:00", false), snap("2026-12-01 10:00:00", false)] };
        // The first is the newest in list order (newest first), so it stays even though it is old.
        assert_eq!(snapshots_to_trim(&h, CUT), 1);
        assert_eq!(trim_history(&mut h, CUT), 1);
        let kept: Vec<_> = h.snapshots.iter().map(|s| s.taken_at.as_str()).collect();
        assert_eq!(kept, ["2026-01-05 10:00:00", "2026-01-04 10:00:00", "2026-12-01 10:00:00"]);
    }

    #[test]
    fn a_malformed_cutoff_or_time_removes_nothing_and_only_known_ages_are_allowed() {
        let mut j = Journal { entries: vec![entry("2026-01-03 10:00:00", true, false)] };
        assert_eq!(trim_journal(&mut j, "later"), 0);
        assert_eq!(trim_journal(&mut j, ""), 0);
        assert!(check_days(90).is_ok());
        for bad in [0, 1, 29, 91, 366, u32::MAX] {
            assert!(check_days(bad).is_err(), "{bad}");
        }
    }

    #[test]
    fn the_note_says_what_is_kept() {
        assert!(KEPT_NOTE.contains("still undo") && KEPT_NOTE.contains("PC was fine here"));
    }
}
