//! Back up and restore Lathe's own data: its settings, profiles, scan history, change log and
//! undo records, in one local file. It never reads or writes a Windows setting, never holds the
//! Claude key (that lives in Windows Credential Manager) and goes nowhere on its own.
//!
//! Restoring puts Lathe's files back as they were. Undo records in the log still describe changes
//! on the PC at the time of the backup, so the preview says so before anything is written.

use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;

/// The only files a backup holds, all in Lathe's own data folder. Anything else is refused,
/// both when making a backup and when reading one, so a doctored file cannot write elsewhere.
pub const FILES: &[(&str, &str)] = &[
    ("journal.json", "Change log and undo records"),
    ("scan-history.json", "Scan history and Timeline"),
    ("scan-record.json", "Automatic fixes record"),
    ("scan-settings.json", "Scan and automatic fix settings"),
    ("watcher.json", "Game profiles and watcher settings"),
    ("watcher-owned.json", "Settings Lathe leaves alone"),
    ("alerts.json", "Alerts, dismissed and snoozed"),
    ("manual-games.json", "Games you added by hand"),
];
const FORMAT: u32 = 1;
pub const MAX_FILE_BYTES: usize = 20 * 1024 * 1024;
pub const MAX_UI_BYTES: usize = 1024 * 1024;

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Bundle {
    pub format: u32,
    pub app_version: String,
    /// When the backup was made, as the app wrote it.
    pub created: String,
    /// File name in Lathe's data folder, to its text.
    pub files: BTreeMap<String, String>,
    /// The screen's own saved choices (profiles, sensitivity, animations), as one JSON text.
    pub ui: Option<String>,
}

fn label(name: &str) -> Option<&'static str> {
    FILES.iter().find(|(n, _)| *n == name).map(|(_, l)| *l)
}

fn is_json(text: &str) -> bool {
    serde_json::from_str::<serde_json::Value>(text).is_ok()
}

/// Makes the backup file text. `files` are what is in the data folder now; a name that is not on
/// the list is an error (a bug), a file that is not valid JSON is left out and named in the second value.
pub fn make(app_version: &str, created: &str, files: Vec<(String, String)>, ui: Option<String>) -> Result<(String, Vec<String>), String> {
    let mut map = BTreeMap::new();
    let mut skipped = Vec::new();
    for (name, text) in files {
        if label(&name).is_none() {
            return Err(format!("{name} is not a file Lathe backs up."));
        }
        if text.len() > MAX_FILE_BYTES || !is_json(&text) {
            skipped.push(name);
            continue;
        }
        map.insert(name, text);
    }
    let ui = ui.filter(|u| u.len() <= MAX_UI_BYTES && is_json(u));
    let bundle = Bundle { format: FORMAT, app_version: app_version.into(), created: created.into(), files: map, ui };
    serde_json::to_string_pretty(&bundle).map(|t| (t, skipped)).map_err(|e| e.to_string())
}

/// Reads a backup file's text and checks all of it before anything is used.
pub fn parse(text: &str) -> Result<Bundle, String> {
    if text.len() > 8 * MAX_FILE_BYTES {
        return Err("That file is far too big to be a Lathe backup.".into());
    }
    let b: Bundle = serde_json::from_str(text).map_err(|_| "That is not a Lathe backup file.".to_string())?;
    if b.format != FORMAT {
        return Err("That backup was made by a different version of Lathe that this one cannot read.".into());
    }
    for (name, body) in &b.files {
        if label(name).is_none() {
            return Err(format!("The backup holds a file Lathe does not use ({name}). Nothing was restored."));
        }
        if body.len() > MAX_FILE_BYTES || !is_json(body) {
            return Err(format!("The backup's copy of {name} is damaged. Nothing was restored."));
        }
    }
    if let Some(u) = &b.ui {
        if u.len() > MAX_UI_BYTES || !is_json(u) {
            return Err("The backup's saved screen choices are damaged. Nothing was restored.".into());
        }
    }
    Ok(b)
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct PreviewRow {
    pub name: String,
    pub label: &'static str,
    /// "new" (not on this PC now), "same", "different" (restoring replaces it) or "keeps" (on this PC, not in the backup: left alone).
    pub change: &'static str,
    /// Entries in the backup's copy, where it is a list or holds one.
    pub items_in_backup: Option<usize>,
    pub items_now: Option<usize>,
}

fn count(text: &str) -> Option<usize> {
    let v: serde_json::Value = serde_json::from_str(text).ok()?;
    match v {
        serde_json::Value::Array(a) => Some(a.len()),
        serde_json::Value::Object(o) => o.values().find_map(|x| x.as_array().map(|a| a.len())),
        _ => None,
    }
}

/// What restoring would do to each file, so the person sees it before anything is written.
pub fn preview(b: &Bundle, current: &BTreeMap<String, String>) -> Vec<PreviewRow> {
    FILES
        .iter()
        .filter_map(|(name, label)| {
            let (theirs, ours) = (b.files.get(*name), current.get(*name));
            let change = match (theirs, ours) {
                (None, None) => return None,
                (None, Some(_)) => "keeps",
                (Some(_), None) => "new",
                (Some(t), Some(o)) if t == o => "same",
                _ => "different",
            };
            Some(PreviewRow { name: (*name).into(), label, change, items_in_backup: theirs.and_then(|t| count(t)), items_now: ours.and_then(|o| count(o)) })
        })
        .collect()
}

/// A marker file in the data folder. While it exists, Lathe's own saves refuse to write, so the
/// running app cannot overwrite what a restore just put back with its older copies in memory.
/// A restore writes it; the app removes it on its next start.
pub const PENDING_FILE: &str = "restore.pending";

/// Fails if a restore is waiting for the app to restart. Every save into the data folder calls this first.
pub fn guard(target: &std::path::Path) -> Result<(), String> {
    match target.parent() {
        Some(dir) if dir.join(PENDING_FILE).exists() => Err("Lathe restored a backup and is restarting. Changes are paused until it has restarted.".into()),
        _ => Ok(()),
    }
}

/// The one sentence the preview shows before the restore button.
pub const RESTORE_NOTE: &str = "This puts Lathe's own files back as they were. It does not change any Windows setting. Undo records in the log still describe what was changed then, so check Restore & log before undoing anything from the backup. Your current files are kept next to the new ones with the ending .before-restore-<time>. Lathe restarts by itself when the restore is done.";

#[cfg(test)]
mod tests {
    use super::*;

    fn files() -> Vec<(String, String)> {
        vec![("journal.json".into(), r#"{"entries":[1,2,3]}"#.into()), ("watcher.json".into(), r#"{"profiles":[]}"#.into())]
    }

    #[test]
    fn a_backup_round_trips_and_names_only_listed_files() {
        let (text, skipped) = make("0.9.0", "2026-12-22T08:00:00Z", files(), Some(r#"{"profiles":{}}"#.into())).unwrap();
        assert!(skipped.is_empty());
        let b = parse(&text).unwrap();
        assert_eq!(b.files.len(), 2);
        assert_eq!(b.ui.as_deref(), Some(r#"{"profiles":{}}"#));
        assert!(make("x", "y", vec![("../../evil.json".into(), "{}".into())], None).is_err());
        assert!(make("x", "y", vec![("secret.json".into(), "{}".into())], None).is_err());
    }

    #[test]
    fn a_damaged_file_is_left_out_of_a_backup_and_named() {
        let (text, skipped) = make("x", "y", vec![("journal.json".into(), "{ broken".into())], None).unwrap();
        assert_eq!(skipped, ["journal.json"]);
        assert!(parse(&text).unwrap().files.is_empty());
    }

    #[test]
    fn a_doctored_backup_is_refused_whole() {
        let wrong_name = r#"{"format":1,"appVersion":"1","created":"x","files":{"..\\x.json":"{}"},"ui":null}"#;
        assert!(parse(wrong_name).unwrap_err().contains("does not use"));
        let outside = r#"{"format":1,"appVersion":"1","created":"x","files":{"C:\\Windows\\a.json":"{}"},"ui":null}"#;
        assert!(parse(outside).is_err());
        let damaged = r#"{"format":1,"appVersion":"1","created":"x","files":{"journal.json":"{ nope"},"ui":null}"#;
        assert!(parse(damaged).unwrap_err().contains("damaged"));
        let future = r#"{"format":2,"appVersion":"1","created":"x","files":{},"ui":null}"#;
        assert!(parse(future).is_err());
        assert!(parse("not json").is_err());
        let bad_ui = r#"{"format":1,"appVersion":"1","created":"x","files":{},"ui":"{ nope"}"#;
        assert!(parse(bad_ui).is_err());
    }

    #[test]
    fn the_preview_says_what_restoring_replaces_adds_or_keeps() {
        let (text, _) = make("x", "y", files(), None).unwrap();
        let b = parse(&text).unwrap();
        let mut now = BTreeMap::new();
        now.insert("journal.json".to_string(), r#"{"entries":[1]}"#.to_string());
        now.insert("watcher.json".to_string(), r#"{"profiles":[]}"#.to_string());
        now.insert("scan-history.json".to_string(), "[]".to_string());
        let rows = preview(&b, &now);
        let get = |n: &str| rows.iter().find(|r| r.name == n).unwrap();
        assert_eq!((get("journal.json").change, get("journal.json").items_in_backup, get("journal.json").items_now), ("different", Some(3), Some(1)));
        assert_eq!(get("watcher.json").change, "same");
        assert_eq!(get("scan-history.json").change, "keeps");
        assert!(rows.iter().all(|r| r.name != "scan-record.json"), "files in neither place are not listed");
    }

    #[test]
    fn saves_are_paused_while_a_restore_waits_for_the_restart() {
        let dir = std::env::temp_dir().join(format!("lathe-guard-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let target = dir.join("journal.json");
        assert!(guard(&target).is_ok());
        std::fs::write(dir.join(PENDING_FILE), "").unwrap();
        assert!(guard(&target).is_err());
        std::fs::remove_file(dir.join(PENDING_FILE)).unwrap();
        assert!(guard(&target).is_ok());
        std::fs::remove_dir_all(&dir).unwrap();
    }

    #[test]
    fn alerts_and_hand_added_games_are_in_the_backup_and_counted() {
        let names: Vec<_> = FILES.iter().map(|(n, _)| *n).collect();
        assert!(names.contains(&"alerts.json") && names.contains(&"manual-games.json"));
        assert_eq!(count(r#"{"active":[{},{}],"history":[{}],"suppressed":[]}"#), Some(2));
        assert_eq!(count(r#"{"games":[{},{},{}]}"#), Some(3));
        // A backup made before these files existed still restores: they are simply not in it.
        let now = BTreeMap::from([("alerts.json".to_string(), r#"{"active":[{}]}"#.to_string())]);
        let b = Bundle { format: 1, app_version: "1".into(), created: "x".into(), files: BTreeMap::new(), ui: None };
        let row = preview(&b, &now).into_iter().find(|r| r.name == "alerts.json").unwrap();
        assert_eq!(row.change, "keeps");
    }

    #[test]
    fn nothing_that_holds_a_key_or_a_machine_secret_is_on_the_list() {
        for (n, _) in FILES {
            assert!(!n.contains("key") && !n.contains("secret") && !n.contains("updater"), "{n}");
        }
        assert!(RESTORE_NOTE.contains("does not change any Windows setting"));
    }
}
