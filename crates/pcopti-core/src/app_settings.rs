//! The few settings Lathe keeps itself, in one small file in its data folder.
//!
//! Today that is one: whether a restore point is made before changes (the box in Settings and the preset in every
//! change dialog). A missing, empty or damaged file means the default, which is ON, because the safe answer to "I
//! cannot tell what you chose" is to make the restore point. A file with a newer format is read for what it holds
//! and never written over by this version.

use serde::{Deserialize, Serialize};

/// Bumped when the file's shape changes. A file with a higher number is from a newer Lathe.
pub const VERSION: u32 = 1;

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AppSettings {
    #[serde(default = "one")]
    pub schema_version: u32,
    /// Make a restore point before applying changes. The change dialog still shows it as a box that can be
    /// unticked for that one change.
    #[serde(default = "yes")]
    pub restore_point_first: bool,
}

fn yes() -> bool {
    true
}
fn one() -> u32 {
    VERSION
}

impl Default for AppSettings {
    fn default() -> Self {
        AppSettings { schema_version: VERSION, restore_point_first: true }
    }
}

impl AppSettings {
    /// Reads the file's text. Anything that is not a settings object gives the defaults.
    pub fn parse(text: &str) -> AppSettings {
        serde_json::from_str(text).unwrap_or_default()
    }

    /// Whether this file came from a newer Lathe, in which case it must not be overwritten.
    pub fn is_newer(&self) -> bool {
        self.schema_version > VERSION
    }

    pub fn to_text(&self) -> Result<String, String> {
        serde_json::to_string_pretty(self).map_err(|e| e.to_string())
    }
}

/// The settings file after "Reset Lathe's settings": every choice back to its default. Only Lathe's own file; Windows is
/// never touched. A file from a newer Lathe is refused, as everywhere else, so an older version cannot erase what it
/// does not understand. `existing` is the file's current text (empty when there is none).
pub fn reset(existing: &str) -> Result<AppSettings, String> {
    if AppSettings::parse(existing).is_newer() {
        return Err("The settings file is from a newer Lathe, so it was left as it is.".into());
    }
    Ok(AppSettings::default())
}

/// The sentence shown when the restore point could not be made and the change was therefore not applied. The change
/// is never made silently without it and never dropped silently either: the person is told what to do.
pub fn restore_point_failed(reason: &str) -> String {
    format!(
        "Lathe could not make a restore point first, so nothing was changed. {reason} You can untick \"Create restore point first\" in this window (or turn it off in Settings) to apply without one."
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn it_is_on_when_the_file_is_missing_empty_or_damaged() {
        for text in ["", "   ", "{", "[]", "null", r#"{"restorePointFirst": "yes"}"#] {
            assert!(AppSettings::parse(text).restore_point_first, "{text:?}");
        }
        assert_eq!(AppSettings::parse("{}"), AppSettings::default());
    }

    #[test]
    fn a_saved_off_reads_back_off_and_round_trips() {
        let off = AppSettings { restore_point_first: false, ..AppSettings::default() };
        let back = AppSettings::parse(&off.to_text().unwrap());
        assert!(!back.restore_point_first);
        assert_eq!(back, off);
    }

    #[test]
    fn a_newer_file_is_recognised_so_it_is_not_overwritten() {
        let newer = AppSettings::parse(r#"{"schemaVersion": 9, "restorePointFirst": false, "somethingNew": 1}"#);
        assert!(newer.is_newer() && !newer.restore_point_first);
        assert!(!AppSettings::default().is_newer());
    }

    #[test]
    fn the_failure_sentence_says_what_happened_and_what_to_do() {
        let s = restore_point_failed("System Protection is off for C:.");
        assert!(s.contains("nothing was changed") && s.contains("System Protection is off") && s.contains("untick"));
    }

    #[test]
    fn reset_gives_the_defaults_from_any_file_that_is_not_newer() {
        let off = AppSettings { restore_point_first: false, ..AppSettings::default() }.to_text().unwrap();
        for text in [off.as_str(), "", "   ", "{", "[]", "null", "\u{0}\u{0}", r#"{"restorePointFirst": "yes"}"#, r#"{"schemaVersion": "x"}"#, "{}"] {
            assert_eq!(reset(text).unwrap(), AppSettings::default(), "{text:?}");
        }
        // What reset writes reads back as the defaults, with the restore point ON.
        let again = AppSettings::parse(&reset(&off).unwrap().to_text().unwrap());
        assert!(again.restore_point_first && !again.is_newer());
    }

    #[test]
    fn reset_leaves_a_newer_file_alone() {
        let err = reset(r#"{"schemaVersion": 9, "restorePointFirst": false}"#).unwrap_err();
        assert!(err.contains("newer Lathe"));
    }
}
