//! Writes the failed-check lines to Lathe's own log file. Local only; a failure to write is not an error
//! the person needs to see, because the log is a help for them and not part of a scan.

use std::path::Path;

/// Adds one line per check that could not be read. Returns whether the file was written.
pub fn write(path: &Path, lines: &[String]) -> bool {
    if lines.is_empty() {
        return true;
    }
    let old = std::fs::read_to_string(path).unwrap_or_default();
    let text = pcopti_core::failure_log::append(&old, &crate::now_local(), lines);
    std::fs::write(path, text).is_ok()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn lines_are_added_to_the_file_and_nothing_written_for_no_lines() {
        let dir = std::env::temp_dir().join(format!("lathe-log-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let p = dir.join("lathe.log");
        assert!(write(&p, &[]));
        assert!(!p.exists());
        assert!(write(&p, &["check a not read: it needs administrator rights".into()]));
        assert!(write(&p, &["check b not read: Windows did not answer in time".into()]));
        let t = std::fs::read_to_string(&p).unwrap();
        assert_eq!(t.lines().count(), 2);
        assert!(t.lines().all(|l| l.contains(" check ")));
        let _ = std::fs::remove_dir_all(&dir);
    }
}
