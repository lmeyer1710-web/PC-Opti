//! Sizes of Lathe's own data files, and "trim older than N days" for the change log and scan snapshots.
//! The rules for what may go are in `pcopti_core::retention`; this file only reads and writes the files.

use pcopti_core::history::History;
use pcopti_core::journal::Journal;
use pcopti_core::retention::{self, Preview, Row};
use std::path::Path;

/// Files in the data folder and what to call them. Only the first two can be trimmed.
const FILES: &[(&str, &str, bool)] = &[
    ("journal.json", "Change log and undo records", true),
    ("scan-history.json", "Scan history and Timeline", true),
    ("alerts.json", "Alerts list", false),
    ("watcher.json", "Game profiles and watcher settings", false),
    ("watcher-owned.json", "Settings Lathe leaves alone", false),
    ("scan-record.json", "Automatic fixes record", false),
    ("scan-settings.json", "Scan and automatic fix settings", false),
    ("manual-games.json", "Games you added", false),
];

fn leak(s: &'static str) -> &'static str {
    s
}

/// What each data file takes. Files that are not there are left out.
pub fn report(dir: &Path) -> Vec<Row> {
    FILES
        .iter()
        .filter_map(|(name, label, trimmable)| {
            let meta = std::fs::metadata(dir.join(name)).ok().filter(|m| m.is_file())?;
            let text = std::fs::read_to_string(dir.join(name)).ok();
            let items = text.and_then(|t| serde_json::from_str::<serde_json::Value>(&t).ok()).and_then(|v| match v {
                serde_json::Value::Array(a) => Some(a.len()),
                serde_json::Value::Object(o) => o.values().find_map(|x| x.as_array().map(|a| a.len())),
                _ => None,
            });
            Some(Row { name: leak(name), label: leak(label), bytes: meta.len(), items, trimmable: *trimmable })
        })
        .collect()
}

/// Local "YYYY-MM-DD HH:MM:SS" for `days` ago.
fn cutoff(days: u32) -> String {
    (chrono::Local::now() - chrono::Duration::days(days as i64)).format("%Y-%m-%d %H:%M:%S").to_string()
}

/// How much "older than `days`" would remove. Writes nothing.
pub fn preview(dir: &Path, days: u32) -> Result<Preview, String> {
    let days = retention::check_days(days)?;
    let c = cutoff(days);
    let j = Journal::try_load(&dir.join("journal.json"))?;
    let h = History::try_load(&dir.join("scan-history.json"))?;
    Ok(Preview { days, log_lines: retention::log_lines_to_trim(&j, &c), snapshots: retention::snapshots_to_trim(&h, &c), kept_note: retention::KEPT_NOTE })
}

/// Removes them. A file that could not be read is an error and is left as it was.
pub fn trim(dir: &Path, days: u32) -> Result<Preview, String> {
    let days = retention::check_days(days)?;
    let c = cutoff(days);
    let jp = dir.join("journal.json");
    let hp = dir.join("scan-history.json");
    let mut j = Journal::try_load(&jp)?;
    let mut h = History::try_load(&hp)?;
    let (lines, snaps) = (retention::trim_journal(&mut j, &c), retention::trim_history(&mut h, &c));
    if lines > 0 {
        j.save(&jp)?;
    }
    if snaps > 0 {
        h.save(&hp)?;
    }
    Ok(Preview { days, log_lines: lines, snapshots: snaps, kept_note: retention::KEPT_NOTE })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn temp(name: &str) -> std::path::PathBuf {
        let d = std::env::temp_dir().join(format!("lathe-retention-{}-{name}", std::process::id()));
        let _ = std::fs::remove_dir_all(&d);
        std::fs::create_dir_all(&d).unwrap();
        d
    }

    #[test]
    fn sizes_are_listed_for_files_that_exist_and_a_damaged_file_stops_a_trim() {
        let d = temp("a");
        std::fs::write(d.join("journal.json"), r#"{"entries":[]}"#).unwrap();
        std::fs::write(d.join("alerts.json"), r#"{"active":[1,2]}"#).unwrap();
        let rows = report(&d);
        let names: Vec<_> = rows.iter().map(|r| r.name).collect();
        assert_eq!(names, ["journal.json", "alerts.json"]);
        assert_eq!(rows[1].items, Some(2));
        assert!(rows[0].trimmable && !rows[1].trimmable);
        std::fs::write(d.join("scan-history.json"), "{ broken").unwrap();
        assert!(trim(&d, 90).is_err());
        assert_eq!(std::fs::read_to_string(d.join("scan-history.json")).unwrap(), "{ broken", "left as it was");
        assert!(trim(&d, 7).is_err(), "only the offered ages");
        std::fs::remove_dir_all(&d).unwrap();
    }

    #[test]
    fn trimming_removes_old_undone_lines_and_keeps_the_rest() {
        let d = temp("b");
        use pcopti_core::journal::JournalEntry;
        use pcopti_core::registry::{Hive, RegValue};
        let old = "2020-01-01 10:00:00";
        let mk = |id: &str, reverted: bool| JournalEntry { id: id.into(), time: old.into(), tweak_id: "t".into(), hive: Hive::Hkcu, path: "p".into(), name: "n".into(), before: None, after: RegValue::Dword(1), reverted, pending: false };
        Journal { entries: vec![mk("1", true), mk("2", false)] }.save(&d.join("journal.json")).unwrap();
        let p = preview(&d, 30).unwrap();
        assert_eq!((p.log_lines, p.snapshots), (1, 0));
        let done = trim(&d, 30).unwrap();
        assert_eq!(done.log_lines, 1);
        let left = Journal::try_load(&d.join("journal.json")).unwrap();
        assert_eq!(left.entries.len(), 1);
        assert!(!left.entries[0].reverted, "the undoable change stays");
        std::fs::remove_dir_all(&d).unwrap();
    }
}
