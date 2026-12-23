//! A local record of exactly what was sent to the AI, and when.
//!
//! One JSON object per line: the time, the model, the size and the full text that left the PC. The text is the
//! same string the preview showed (`AiInput::to_json`), so it holds only what the allowlists let through: no
//! network names, serials or user names. The file never leaves the PC, and only the newest entries are kept.

use serde::{Deserialize, Serialize};

/// How many sends are kept; older ones go first.
pub const MAX_ENTRIES: usize = 20;

#[derive(Serialize, Deserialize, Clone, Debug, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct SentEntry {
    pub at: String,
    pub model: String,
    pub bytes: usize,
    pub text: String,
}

/// One line for the log (no line break inside: JSON escapes them).
pub fn entry(at: &str, model: &str, text: &str) -> String {
    serde_json::to_string(&SentEntry { at: at.to_string(), model: model.to_string(), bytes: text.len(), text: text.to_string() }).expect("plain strings serialise")
}

/// The log with one more entry, cut to the newest `MAX_ENTRIES` lines.
pub fn append(old: &str, line: &str) -> String {
    let mut lines: Vec<&str> = old.lines().filter(|l| !l.trim().is_empty()).collect();
    lines.push(line);
    let from = lines.len().saturating_sub(MAX_ENTRIES);
    let mut out = lines[from..].join("\n");
    out.push('\n');
    out
}

/// The entries of a log, newest first. A damaged line is skipped, never an error.
pub fn read(text: &str) -> Vec<SentEntry> {
    let mut v: Vec<SentEntry> = text.lines().filter_map(|l| serde_json::from_str(l).ok()).collect();
    v.reverse();
    v
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn an_entry_round_trips_and_stays_on_one_line() {
        let l = entry("2026-12-22 14:00:00", "opus", "line one\nline two \"quoted\"");
        assert!(!l.contains('\n'));
        let got = read(&format!("{l}\n"));
        assert_eq!(got.len(), 1);
        assert_eq!(got[0].text, "line one\nline two \"quoted\"");
        assert_eq!(got[0].bytes, got[0].text.len());
    }

    #[test]
    fn only_the_newest_entries_are_kept_newest_first_and_damage_is_skipped() {
        let mut log = String::from("not json\n");
        for i in 0..(MAX_ENTRIES + 5) {
            log = append(&log, &entry(&format!("t{i}"), "m", "x"));
        }
        let got = read(&log);
        assert_eq!(got.len(), MAX_ENTRIES);
        assert_eq!(got[0].at, format!("t{}", MAX_ENTRIES + 4));
        assert_eq!(got.last().unwrap().at, "t5");
    }
}
