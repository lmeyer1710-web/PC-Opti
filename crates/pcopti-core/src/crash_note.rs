//! The note Lathe leaves on this PC when Lathe itself crashes.
//!
//! It holds the version, the time, where in Lathe's own code it stopped and the error text, all cleaned the same way as
//! a support report (user name, computer name, e-mail, addresses and profile paths removed). Nothing is sent anywhere:
//! the note is a file in the data folder that the person may open at the next start, or ignore.

use crate::scan::redact_with;

/// Longest error text kept, in characters.
pub const MAX_MESSAGE: usize = 600;

/// A code location kept to its last two folders and the file, forward slashes only. The build machine's folders and
/// anything that looks like a profile path never appear.
pub fn short_location(location: &str) -> String {
    let parts: Vec<&str> = location.split(['/', '\\']).filter(|p| !p.is_empty()).collect();
    let keep = parts.len().saturating_sub(3);
    parts[keep..].join("/")
}

/// The note as plain text. `where_` is the code location, `message` the error text; `private` is what the caller knows
/// to be personal on this PC (Windows user name, computer name).
pub fn note(version: &str, when: &str, where_: &str, message: &str, private: &[String]) -> String {
    let msg: String = message.chars().take(MAX_MESSAGE).collect();
    let body = format!(
        "Lathe crash note\nLathe {version} stopped by itself at {when}.\nWhere in Lathe: {}\nWhat it said: {}\n\nThis note was written on this PC and was not sent anywhere. Names, addresses and profile folders were removed, but read it before you share it. If you report the problem, this is the part worth pasting.\n",
        short_location(where_),
        msg.trim()
    );
    redact_with(&body, private)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_location_keeps_only_the_last_folders_and_the_file() {
        assert_eq!(short_location("C:\\Users\\Sam\\work\\pc-opti\\src-tauri\\src\\scan.rs"), "src-tauri/src/scan.rs");
        assert_eq!(short_location("/home/runner/work/PC-Opti/crates/pcopti-core/src/vram.rs"), "pcopti-core/src/vram.rs");
        assert_eq!(short_location("main.rs"), "main.rs");
        assert_eq!(short_location(""), "");
    }

    #[test]
    fn the_note_has_no_user_name_computer_name_path_or_address() {
        let t = note(
            "0.9.5",
            "2026-12-23 13:20",
            "C:\\Users\\Sam\\code\\pc-opti\\src-tauri\\src\\scan.rs",
            "called `unwrap()` on an `Err` value: could not open C:\\Users\\Sam\\AppData\\Roaming\\PC-Opti\\scan.json for SAM-PC at 192.168.1.20 (sam@example.com)",
            &["Sam".to_string(), "SAM-PC".to_string()],
        );
        for bad in ["Sam", "SAM-PC", "192.168.1.20", "sam@example.com", "Users\\Sam"] {
            assert!(!t.contains(bad), "{bad} in {t}");
        }
        assert!(t.contains("src-tauri/src/scan.rs"), "{t}");
        assert!(t.contains("Lathe 0.9.5"), "{t}");
        assert!(t.contains("not sent anywhere"), "{t}");
    }

    #[test]
    fn a_long_error_is_cut() {
        let t = note("1", "now", "a.rs", &"x".repeat(5000), &[]);
        assert!(t.len() < 1200, "{}", t.len());
    }
}
