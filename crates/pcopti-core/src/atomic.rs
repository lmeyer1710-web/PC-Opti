//! Crash-safe file writes for Lathe's own data (settings, history, undo records and so on).
//!
//! The new contents go to a temporary file beside the real one, are flushed to the disk, and only then replace
//! the real file in one step. So a crash, a power cut or a full disk at any moment leaves either the complete old
//! file or the complete new one, never a half-written file, and never an empty one (a plain rename can come back
//! as an empty file after a power cut if the data was never flushed).
//!
//! If anything fails, the old file is untouched and the temporary file is removed.

use std::fs::File;
use std::io::Write;
use std::path::{Path, PathBuf};

fn temp_path(path: &Path) -> PathBuf {
    let name = path.file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or_else(|| "data".into());
    path.with_file_name(format!("{name}.tmp"))
}

/// Replaces `path` with `bytes`, creating the folder if needed.
pub fn write(path: &Path, bytes: &[u8]) -> Result<(), String> {
    write_with(path, |f| f.write_all(bytes))
}

/// Like `write`, but the caller fills the temporary file. An error from `fill` leaves the real file as it was.
pub fn write_with(path: &Path, fill: impl FnOnce(&mut File) -> std::io::Result<()>) -> Result<(), String> {
    if let Some(dir) = path.parent().filter(|d| !d.as_os_str().is_empty()) {
        std::fs::create_dir_all(dir).map_err(|e| format!("Could not create the data folder: {e}"))?;
    }
    let tmp = temp_path(path);
    let result = (|| -> Result<(), String> {
        // A leftover from an earlier crash is simply overwritten.
        let mut f = File::create(&tmp).map_err(|e| format!("Could not write {}: {e}", tmp.display()))?;
        fill(&mut f).map_err(|e| format!("Could not write {}: {e}", tmp.display()))?;
        f.flush().map_err(|e| e.to_string())?;
        f.sync_all().map_err(|e| format!("Could not flush {}: {e}", tmp.display()))?;
        drop(f);
        replace(&tmp, path)
    })();
    if result.is_err() {
        let _ = std::fs::remove_file(&tmp);
    }
    result
}

/// Renames over the real file. On Windows a virus scanner or indexer can hold the file for a moment, so a few
/// short retries are made before giving up.
fn replace(tmp: &Path, path: &Path) -> Result<(), String> {
    let mut last = String::new();
    for attempt in 0..4 {
        match std::fs::rename(tmp, path) {
            Ok(()) => return Ok(()),
            Err(e) => last = e.to_string(),
        }
        if attempt < 3 {
            std::thread::sleep(std::time::Duration::from_millis(25 * (attempt + 1)));
        }
    }
    Err(format!("Could not replace {}: {last}", path.display()))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn dir(name: &str) -> PathBuf {
        let d = std::env::temp_dir().join(format!("lathe-atomic-{name}-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&d);
        std::fs::create_dir_all(&d).unwrap();
        d
    }

    #[test]
    fn a_write_replaces_the_file_and_leaves_no_temporary_file() {
        let d = dir("replace");
        let p = d.join("settings.json");
        write(&p, b"old").unwrap();
        write(&p, b"new").unwrap();
        assert_eq!(std::fs::read(&p).unwrap(), b"new");
        assert!(!d.join("settings.json.tmp").exists());
    }

    #[test]
    fn a_failure_in_the_middle_of_a_write_keeps_the_old_file_whole() {
        let d = dir("midway");
        let p = d.join("journal.json");
        write(&p, b"the complete old file").unwrap();
        let r = write_with(&p, |f| {
            f.write_all(b"half of the new fi")?;
            Err(std::io::Error::new(std::io::ErrorKind::Other, "disk full"))
        });
        assert!(r.is_err());
        assert_eq!(std::fs::read(&p).unwrap(), b"the complete old file");
        assert!(!d.join("journal.json.tmp").exists(), "the half-written temporary file is removed");
    }

    #[test]
    fn a_first_write_that_fails_leaves_no_file_at_all() {
        let d = dir("first");
        let p = d.join("new.json");
        assert!(write_with(&p, |_| Err(std::io::Error::new(std::io::ErrorKind::Other, "boom"))).is_err());
        assert!(!p.exists());
        assert!(!d.join("new.json.tmp").exists());
    }

    #[test]
    fn a_leftover_temporary_file_from_an_earlier_crash_is_overwritten() {
        let d = dir("leftover");
        let p = d.join("history.json");
        std::fs::write(d.join("history.json.tmp"), b"junk from a crash").unwrap();
        write(&p, b"fresh").unwrap();
        assert_eq!(std::fs::read(&p).unwrap(), b"fresh");
        assert!(!d.join("history.json.tmp").exists());
    }

    #[test]
    fn the_folder_is_created_when_missing() {
        let d = dir("mkdir");
        let p = d.join("a").join("b").join("c.json");
        write(&p, b"{}").unwrap();
        assert_eq!(std::fs::read(&p).unwrap(), b"{}");
    }

    #[test]
    fn a_target_that_cannot_be_replaced_reports_an_error_and_cleans_up() {
        let d = dir("blocked");
        let p = d.join("target");
        std::fs::create_dir_all(p.join("inner")).unwrap(); // a non-empty folder where the file should go
        assert!(write(&p, b"x").is_err());
        assert!(!d.join("target.tmp").exists());
        assert!(p.join("inner").exists());
    }
}
