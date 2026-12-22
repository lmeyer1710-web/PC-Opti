//! Reads and writes Lathe's own data folder for backup and restore. Only the files on the list in
//! `pcopti_core::data_backup::FILES` are ever touched, each by its fixed name inside `dir`.

use pcopti_core::data_backup::{self, Bundle, FILES, MAX_FILE_BYTES};
use std::collections::BTreeMap;
use std::path::Path;

/// The listed files that exist in `dir` now. A file that is too big or not text is skipped.
pub fn read_current(dir: &Path) -> BTreeMap<String, String> {
    let mut out = BTreeMap::new();
    for (name, _) in FILES {
        let p = dir.join(name);
        if std::fs::metadata(&p).map(|m| m.is_file() && m.len() as usize <= MAX_FILE_BYTES).unwrap_or(false) {
            if let Ok(t) = std::fs::read_to_string(&p) {
                out.insert((*name).to_string(), t);
            }
        }
    }
    out
}

/// The backup file text for what is in `dir` now. The second value names files left out as damaged.
pub fn make(dir: &Path, app_version: &str, created: &str, ui: Option<String>) -> Result<(String, Vec<String>), String> {
    data_backup::make(app_version, created, read_current(dir).into_iter().collect(), ui)
}

/// Puts a checked backup's files into `dir`. Everything was checked by `parse` first. Each file is
/// written beside its target and moved into place, and the file it replaces is kept as
/// `<name>.before-restore-<stamp>` (a second restore never overwrites the first one's copy).
/// A `restore.pending` marker is written first and left in place: Lathe's saves pause until the
/// app restarts and removes it, so the running app's older copies cannot overwrite the restored files.
/// Returns the names written.
pub fn restore(dir: &Path, b: &Bundle, stamp: &str) -> Result<Vec<String>, String> {
    let stamp: String = stamp.chars().filter(|c| c.is_ascii_digit()).take(14).collect();
    let stamp = if stamp.is_empty() { "0".to_string() } else { stamp };
    if let Some(bad) = b.files.keys().find(|n| !FILES.iter().any(|(f, _)| f == n)) {
        return Err(format!("{bad} is not a file Lathe restores."));
    }
    std::fs::create_dir_all(dir).map_err(|e| format!("Could not open Lathe's data folder: {e}"))?;
    std::fs::write(dir.join(data_backup::PENDING_FILE), "").map_err(|e| format!("Could not prepare the restore: {e}. Nothing was changed."))?;
    let abort = |msg: String| {
        // Nothing was replaced yet, so the app can go on as it was.
        let _ = std::fs::remove_file(dir.join(data_backup::PENDING_FILE));
        msg
    };
    // Stage every file first, so a full disk or a locked folder stops before anything is replaced.
    let mut staged = Vec::new();
    for (name, body) in &b.files {
        let tmp = dir.join(format!("{name}.restoring"));
        if let Err(e) = std::fs::write(&tmp, body) {
            let _ = std::fs::remove_file(&tmp);
            for (_, t) in &staged {
                let _ = std::fs::remove_file(t);
            }
            return Err(abort(format!("Could not write {name}: {e}. Nothing was changed.")));
        }
        staged.push((name.clone(), tmp));
    }
    let mut done = Vec::new();
    for (name, tmp) in staged {
        let target = dir.join(&name);
        if target.is_file() {
            std::fs::copy(&target, dir.join(format!("{name}.before-restore-{stamp}"))).map_err(|e| format!("Could not keep your current {name}: {e}. Stopped; the files already restored are listed in the log."))?;
        }
        std::fs::rename(&tmp, &target).map_err(|e| format!("Could not put {name} back: {e}."))?;
        done.push(name);
    }
    Ok(done)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn temp(name: &str) -> std::path::PathBuf {
        let d = std::env::temp_dir().join(format!("lathe-backup-{}-{name}", std::process::id()));
        let _ = std::fs::remove_dir_all(&d);
        std::fs::create_dir_all(&d).unwrap();
        d
    }

    #[test]
    fn backup_then_restore_brings_the_files_back_and_keeps_the_ones_it_replaced() {
        let dir = temp("round");
        std::fs::write(dir.join("journal.json"), r#"{"entries":[1,2]}"#).unwrap();
        std::fs::write(dir.join("updater.json"), r#"{"never":"saved"}"#).unwrap();
        let (text, skipped) = make(&dir, "0.9.0", "2026-12-22T08:00:00Z", None).unwrap();
        assert!(skipped.is_empty());
        assert!(!text.contains("never"), "files off the list are not in the backup");
        std::fs::write(dir.join("journal.json"), r#"{"entries":[]}"#).unwrap();
        let b = data_backup::parse(&text).unwrap();
        assert_eq!(restore(&dir, &b, "20261222080000").unwrap(), ["journal.json"]);
        assert_eq!(std::fs::read_to_string(dir.join("journal.json")).unwrap(), r#"{"entries":[1,2]}"#);
        assert_eq!(std::fs::read_to_string(dir.join("journal.json.before-restore-20261222080000")).unwrap(), r#"{"entries":[]}"#);
        assert!(!dir.join("journal.json.restoring").exists());
        assert!(dir.join(data_backup::PENDING_FILE).exists(), "saves stay paused until the app restarts");
        assert!(data_backup::guard(&dir.join("journal.json")).is_err());
        // A second restore keeps the first one's copy.
        std::fs::write(dir.join("journal.json"), r#"{"entries":[9]}"#).unwrap();
        restore(&dir, &b, "20261222090000").unwrap();
        assert_eq!(std::fs::read_to_string(dir.join("journal.json.before-restore-20261222080000")).unwrap(), r#"{"entries":[]}"#);
        assert_eq!(std::fs::read_to_string(dir.join("journal.json.before-restore-20261222090000")).unwrap(), r#"{"entries":[9]}"#);
        assert!(dir.join("updater.json").is_file(), "other files are untouched");
        std::fs::remove_dir_all(&dir).unwrap();
    }

    #[test]
    fn restoring_into_an_empty_folder_creates_the_files() {
        let src = temp("src");
        std::fs::write(src.join("watcher.json"), r#"{"a":[1]}"#).unwrap();
        let (text, _) = make(&src, "x", "y", None).unwrap();
        let dst = temp("dst").join("deeper");
        restore(&dst, &data_backup::parse(&text).unwrap(), "1").unwrap();
        assert_eq!(std::fs::read_to_string(dst.join("watcher.json")).unwrap(), r#"{"a":[1]}"#);
        assert!(!dst.join("watcher.json.before-restore-1").exists());
        std::fs::remove_dir_all(&src).unwrap();
        std::fs::remove_dir_all(dst.parent().unwrap()).unwrap();
    }

    #[test]
    fn a_hand_built_bundle_with_an_outside_name_writes_nothing() {
        let dir = temp("evil");
        let mut files = BTreeMap::new();
        files.insert("journal.json".to_string(), "{}".to_string());
        files.insert("..\\evil.json".to_string(), "{}".to_string());
        let b = Bundle { format: 1, app_version: "x".into(), created: "y".into(), files, ui: None };
        assert!(restore(&dir, &b, "1").is_err());
        assert_eq!(std::fs::read_dir(&dir).unwrap().count(), 0, "nothing was written, not even the good file or the marker");
        std::fs::remove_dir_all(&dir).unwrap();
    }
}
