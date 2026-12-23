//! What Lathe changed, grouped by the action that changed it, for the Restore & log screen.
//!
//! One apply writes several registry values with the same time and the same tweak id; this shows them as one
//! change with the values inside, newest first. Each value keeps the id of its undo record, so the screen can
//! link a change to its undo. Nothing here reads the PC, and nothing here changes anything.

use crate::journal::{Journal, JournalEntry};
use serde::Serialize;

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ChangedValue {
    /// The undo record. Pass it to the existing undo command to put this one value back.
    pub undo_record: String,
    pub target: String,
    pub from: String,
    pub to: String,
    pub undone: bool,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct TweakChange {
    /// The tweak or repair that made the change, as Lathe names it internally.
    pub tweak_id: String,
    /// When it was made, "YYYY-MM-DD HH:MM:SS" local, the same layout as the change log.
    pub time: String,
    /// "startup" for a startup program or the "Start Lathe with Windows" value, otherwise "registry".
    pub kind: &'static str,
    pub values: Vec<ChangedValue>,
    /// "none", "some" or "all" of the values have been put back.
    pub undone: &'static str,
}

fn describe(e: &JournalEntry) -> (&'static str, String, String, String) {
    match crate::startup::describe(e) {
        Some((target, from, to)) => ("startup", target, from, to),
        None => ("registry", e.target(), e.before_text(), e.after.to_string()),
    }
}

/// Newest first. A change still being written (`pending`) has not happened yet and is left out.
pub fn tweak_history(journal: &Journal) -> Vec<TweakChange> {
    let mut out: Vec<TweakChange> = Vec::new();
    // `journal.entries` is newest first; entries of one action are next to each other.
    for e in journal.entries.iter().filter(|e| !e.pending) {
        let (kind, target, from, to) = describe(e);
        let value = ChangedValue { undo_record: e.id.clone(), target, from, to, undone: e.reverted };
        match out.last_mut() {
            Some(last) if last.tweak_id == e.tweak_id && last.time == e.time => last.values.push(value),
            _ => out.push(TweakChange { tweak_id: e.tweak_id.clone(), time: e.time.clone(), kind, values: vec![value], undone: "none" }),
        }
    }
    for c in &mut out {
        let n = c.values.iter().filter(|v| v.undone).count();
        c.undone = if n == 0 { "none" } else if n == c.values.len() { "all" } else { "some" };
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::registry::{Hive, RegValue};

    fn entry(id: &str, time: &str, tweak: &str, name: &str, reverted: bool, pending: bool) -> JournalEntry {
        JournalEntry {
            id: id.into(),
            time: time.into(),
            tweak_id: tweak.into(),
            hive: Hive::Hklm,
            path: r"SOFTWARE\Test".into(),
            name: name.into(),
            before: None,
            after: RegValue::Dword(1),
            reverted,
            pending,
        }
    }

    #[test]
    fn values_written_together_are_one_change_and_each_keeps_its_undo_record() {
        let j = Journal {
            entries: vec![
                entry("c", "2026-12-22 10:00:00", "game-mode", "B", false, false),
                entry("b", "2026-12-22 10:00:00", "game-mode", "A", false, false),
                entry("a", "2026-12-21 09:00:00", "timer", "T", false, false),
            ],
        };
        let h = tweak_history(&j);
        assert_eq!(h.len(), 2);
        assert_eq!(h[0].tweak_id, "game-mode");
        assert_eq!(h[0].values.iter().map(|v| v.undo_record.as_str()).collect::<Vec<_>>(), ["c", "b"]);
        assert_eq!(h[0].values[0].from, "(not set)");
        assert_eq!(h[1].time, "2026-12-21 09:00:00");
    }

    #[test]
    fn undone_says_none_some_or_all_and_a_pending_write_is_not_listed() {
        let j = Journal {
            entries: vec![
                entry("p", "2026-12-23 08:00:00", "x", "P", false, true),
                entry("b", "2026-12-22 10:00:00", "game-mode", "B", true, false),
                entry("a", "2026-12-22 10:00:00", "game-mode", "A", false, false),
                entry("d", "2026-12-20 10:00:00", "t", "D", true, false),
                entry("e", "2026-12-19 10:00:00", "u", "E", false, false),
            ],
        };
        let h = tweak_history(&j);
        assert_eq!(h.len(), 3, "the pending write is left out");
        assert_eq!(h[0].undone, "some");
        assert_eq!(h[1].undone, "all");
        assert_eq!(h[2].undone, "none");
    }

    #[test]
    fn the_same_tweak_at_a_different_time_is_a_separate_change() {
        let j = Journal { entries: vec![entry("b", "2026-12-22 10:00:00", "t", "A", false, false), entry("a", "2026-12-21 10:00:00", "t", "A", false, false)] };
        assert_eq!(tweak_history(&j).len(), 2);
    }
}
