//! Version stamp for Lathe's own data files.
//!
//! Every file Lathe writes carries `"schemaVersion"`. Files written before this existed (v0.7 to v0.9) have
//! none, and count as version 0: they are read as they are and stamped on the next save. A file with a
//! *higher* version than this build knows was written by a newer Lathe. It is never read as if it were ours
//! and never overwritten; the person is told to update.
//!
//! Adding a field the old code can ignore does not need a new version. Bump `VERSION` only for a change an
//! older build would misread, and add a migration step in `migrate` for it.

use serde::{de::DeserializeOwned, Serialize};
use serde_json::Value;
use std::path::Path;

/// What this build writes and understands.
pub const VERSION: u32 = 1;
const KEY: &str = "schemaVersion";

/// The version a file's text declares. No stamp means 0 (written before versioning). Text that is not a JSON
/// object has no stamp either; reading it will fail later with its own message.
pub fn version_of(text: &str) -> u32 {
    serde_json::from_str::<Value>(text)
        .ok()
        .and_then(|v| v.get(KEY).and_then(|n| n.as_u64()))
        .map(|n| u32::try_from(n).unwrap_or(u32::MAX))
        .unwrap_or(0)
}

fn newer_message(what: &str, found: u32) -> String {
    format!(
        "The {what} was written by a newer version of Lathe (file version {found}; this version understands up to {VERSION}). It was left as it is. Update Lathe to use it."
    )
}

/// Error if the text comes from a newer Lathe.
pub fn refuse_newer(text: &str, what: &str) -> Result<(), String> {
    let v = version_of(text);
    if v > VERSION {
        Err(newer_message(what, v))
    } else {
        Ok(())
    }
}

/// Brings an older file's JSON up to the current layout. Version 0 to 1 changes nothing but the stamp.
/// A later change that moves data goes here, one step per version, and must keep undo records.
fn migrate(value: Value, _from: u32) -> Value {
    value
}

/// Reads a data file's text: refuses a newer version, migrates an older one, then parses.
pub fn parse<T: DeserializeOwned>(text: &str, what: &str) -> Result<T, String> {
    refuse_newer(text, what)?;
    let value: Value = serde_json::from_str(text).map_err(|e| format!("The {what} could not be read ({e}); it was left as it is"))?;
    let from = version_of(text);
    let value = migrate(value, from);
    serde_json::from_value(value).map_err(|e| format!("The {what} could not be read ({e}); it was left as it is"))
}

/// The text to write: the value plus its version stamp.
pub fn to_text<T: Serialize>(v: &T, pretty: bool) -> Result<String, String> {
    let mut value = serde_json::to_value(v).map_err(|e| e.to_string())?;
    if let Some(o) = value.as_object_mut() {
        o.insert(KEY.to_string(), Value::from(VERSION));
    }
    if pretty {
        serde_json::to_string_pretty(&value)
    } else {
        serde_json::to_string(&value)
    }
    .map_err(|e| e.to_string())
}

/// Writes the value, stamped, with the atomic writer. Refuses if the file on disk is from a newer Lathe.
pub fn save<T: Serialize>(path: &Path, v: &T, what: &str, pretty: bool) -> Result<(), String> {
    if let Ok(existing) = std::fs::read_to_string(path) {
        refuse_newer(&existing, what)?;
    }
    crate::atomic::write(path, to_text(v, pretty)?.as_bytes())
}

/// Reads a data file. A missing file gives the default; a file from a newer Lathe or one that cannot be read
/// is an error, so the caller never saves over it.
pub fn try_load<T: DeserializeOwned + Default>(path: &Path, what: &str) -> Result<T, String> {
    match std::fs::read_to_string(path) {
        Ok(s) => parse(&s, what),
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(T::default()),
        Err(e) => Err(format!("The {what} could not be read ({e}); it was left as it is")),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::history::History;
    use crate::journal::Journal;
    use crate::tray::TraySetting;
    use crate::watcher::Owned;
    use std::path::PathBuf;

    fn fixture(version: &str, name: &str) -> PathBuf {
        Path::new(env!("CARGO_MANIFEST_DIR")).join("tests/fixtures/data").join(version).join(name)
    }

    fn scratch(tag: &str) -> PathBuf {
        let d = std::env::temp_dir().join(format!("lathe-schema-{tag}-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&d);
        std::fs::create_dir_all(&d).unwrap();
        d
    }

    #[test]
    fn old_files_have_no_stamp_and_count_as_zero() {
        let t = std::fs::read_to_string(fixture("v0.7", "journal.json")).unwrap();
        assert_eq!(version_of(&t), 0);
        assert_eq!(version_of("{\"schemaVersion\":1}"), 1);
        assert_eq!(version_of("not json"), 0);
    }

    /// The undo records of every released layout load whole: ids, reverted and pending flags, values.
    #[test]
    fn every_old_journal_loads_with_all_undo_records() {
        for v in ["v0.7", "v0.8", "v0.9"] {
            let j = Journal::try_load(&fixture(v, "journal.json")).unwrap_or_else(|e| panic!("{v}: {e}"));
            assert_eq!(j.entries.len(), 3, "{v}");
            assert!(j.entries[0].pending && !j.entries[0].reverted, "{v}");
            assert!(j.entries[1].reverted && j.entries[1].before.is_none(), "{v}");
            assert_eq!(j.entries[2].tweak_id, "power-throttling", "{v}");
        }
    }

    #[test]
    fn migrating_keeps_every_undo_record_and_adds_the_stamp() {
        for v in ["v0.7", "v0.8", "v0.9"] {
            let d = scratch(v);
            let p = d.join("journal.json");
            let j = Journal::try_load(&fixture(v, "journal.json")).unwrap();
            j.save(&p).unwrap();
            assert_eq!(version_of(&std::fs::read_to_string(&p).unwrap()), VERSION);
            let again = Journal::try_load(&p).unwrap();
            assert_eq!(serde_json::to_value(&j).unwrap(), serde_json::to_value(&again).unwrap(), "{v}");
            let _ = std::fs::remove_dir_all(&d);
        }
    }

    #[test]
    fn old_watcher_list_history_and_tray_load() {
        for v in ["v0.7", "v0.8", "v0.9"] {
            let o = Owned::try_load(&fixture(v, "watcher-owned.json")).unwrap();
            assert_eq!(o.tweak_ids(), vec!["game-mode".to_string(), "hags".to_string()], "{v}");
        }
        let h = History::try_load(&fixture("v0.9", "scan-history.json")).unwrap();
        assert_eq!(h.snapshots.len(), 2);
        assert!(h.snapshots[0].fine);
        assert!(TraySetting::load(&fixture("v0.9", "tray.json")).enabled);
    }

    #[test]
    fn a_missing_file_is_empty_not_an_error() {
        let d = scratch("missing");
        assert!(Journal::try_load(&d.join("nope.json")).unwrap().entries.is_empty());
        let _ = std::fs::remove_dir_all(&d);
    }

    #[test]
    fn a_newer_file_is_refused_with_a_clear_message_and_never_overwritten() {
        let d = scratch("newer");
        let p = d.join("journal.json");
        let newer = r#"{"schemaVersion":99,"entries":[],"somethingNew":true}"#;
        std::fs::write(&p, newer).unwrap();
        let e = Journal::try_load(&p).unwrap_err();
        assert!(e.contains("newer version of Lathe") && e.contains("99") && e.contains("left as it is"), "{e}");
        assert!(e.contains("change log"));
        // A save must not replace it either, even from a caller that skipped the check.
        let j = Journal::default();
        let e = j.save(&p).unwrap_err();
        assert!(e.contains("newer version of Lathe"), "{e}");
        assert_eq!(std::fs::read_to_string(&p).unwrap(), newer);
        // The lenient loaders fall back to empty, and their saves are still refused.
        assert!(Journal::load(&p).entries.is_empty());
        let tray = TraySetting { enabled: true };
        std::fs::write(d.join("tray.json"), r#"{"schemaVersion":7,"enabled":false}"#).unwrap();
        assert!(!TraySetting::load(&d.join("tray.json")).enabled);
        assert!(tray.save(&d.join("tray.json")).is_err());
        assert!(std::fs::read_to_string(d.join("tray.json")).unwrap().contains("\"schemaVersion\":7"));
        let _ = std::fs::remove_dir_all(&d);
    }

    #[test]
    fn a_damaged_file_is_an_error_and_left_alone() {
        let d = scratch("damaged");
        let p = d.join("scan-history.json");
        std::fs::write(&p, "{ not json").unwrap();
        assert!(History::try_load(&p).is_err());
        assert_eq!(std::fs::read_to_string(&p).unwrap(), "{ not json");
        let _ = std::fs::remove_dir_all(&d);
    }
}
