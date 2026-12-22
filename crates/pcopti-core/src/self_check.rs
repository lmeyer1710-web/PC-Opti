//! "What is Lathe itself doing on this PC?": a plain list of facts about Lathe, with no score and no verdict.
//!
//! Rows: its version, how much space its data folder takes, whether it runs as administrator, which devices it
//! uses (the microphone, only for Desk sonar), which optional helpers are installed, when it last made a backup and when it last checked for an
//! update. Everything is fixed text plus numbers the caller read; nothing from the PC (a user name, a path, a
//! game or network name) is put into a row.
//!
//! The caller reads the PC and the data folder and passes the result in; this module only words it, so it can
//! be tested without Windows.

use serde::Serialize;

/// What is known about the last backup of Lathe's own data.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Backup {
    /// This build has no backup feature (or it could not be asked).
    NotAvailable,
    /// The feature exists and no backup has been made.
    Never,
    /// Local time of the last backup, "YYYY-MM-DD HH:MM:SS".
    At(String),
}

#[derive(Clone, Debug)]
pub struct Inputs {
    pub version: String,
    /// Size in bytes of each file in the data folder.
    pub data_file_sizes: Vec<u64>,
    pub elevated: bool,
    pub fan_service_installed: bool,
    pub backup: Backup,
    /// Unix seconds of the last finished update check, if one was recorded.
    pub last_update_check: Option<u64>,
    /// Unix seconds now.
    pub now: u64,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Row {
    pub id: &'static str,
    pub label: &'static str,
    pub value: String,
}

fn row(id: &'static str, label: &'static str, value: impl Into<String>) -> Row {
    Row { id, label, value: value.into() }
}

/// "12 KB", "3.4 MB". Plain units, one decimal from megabytes up.
pub fn size_text(bytes: u64) -> String {
    const KB: u64 = 1024;
    const MB: u64 = KB * 1024;
    const GB: u64 = MB * 1024;
    if bytes < KB {
        format!("{bytes} bytes")
    } else if bytes < MB {
        format!("{} KB", bytes / KB)
    } else if bytes < GB {
        format!("{:.1} MB", bytes as f64 / MB as f64)
    } else {
        format!("{:.1} GB", bytes as f64 / GB as f64)
    }
}

/// "just now", "5 minutes ago", "3 hours ago", "2 days ago". A time in the future reads as "just now" (the
/// PC clock was set back), never as a negative age.
pub fn ago_text(then: u64, now: u64) -> String {
    let s = now.saturating_sub(then);
    let (n, unit) = match s {
        0..=59 => return "just now".into(),
        60..=3599 => (s / 60, "minute"),
        3600..=86399 => (s / 3600, "hour"),
        _ => (s / 86400, "day"),
    };
    format!("{n} {unit}{} ago", if n == 1 { "" } else { "s" })
}

pub fn compose(i: &Inputs) -> Vec<Row> {
    let files = i.data_file_sizes.len();
    let total: u64 = i.data_file_sizes.iter().sum();
    let data = match files {
        0 => "No saved data yet.".to_string(),
        1 => format!("1 file, {}.", size_text(total)),
        n => format!("{n} files, {}.", size_text(total)),
    };
    vec![
        row("version", "Lathe version", i.version.clone()),
        row("data", "Saved data on this PC", data),
        row(
            "admin",
            "Administrator rights",
            if i.elevated { "Running as administrator." } else { "Not running as administrator. Some checks and tweaks say so when they need it." },
        ),
        row("privacy", "Microphone and camera", "Microphone: used only by Desk sonar, only while you press Start, and a badge shows while it runs. Camera: not used."),
        row(
            "fan-service",
            "Fan control helper (optional)",
            if i.fan_service_installed { "Installed." } else { "Not installed." },
        ),
        row(
            "backup",
            "Last backup of Lathe's data",
            match &i.backup {
                Backup::NotAvailable => "Not available in this version.".to_string(),
                Backup::Never => "No backup made yet.".to_string(),
                Backup::At(t) => format!("{t}."),
            },
        ),
        row(
            "update-check",
            "Last update check",
            match i.last_update_check {
                Some(t) => format!("{}.", ago_text(t, i.now)),
                None => "Not checked yet.".to_string(),
            },
        ),
    ]
}

#[cfg(test)]
mod tests {
    use super::*;

    fn inputs() -> Inputs {
        Inputs {
            version: "0.8.0".into(),
            data_file_sizes: vec![2048, 1_500_000],
            elevated: false,
            fan_service_installed: false,
            backup: Backup::NotAvailable,
            last_update_check: Some(1_000_000),
            now: 1_000_000 + 2 * 3600 + 5,
        }
    }

    fn value<'a>(rows: &'a [Row], id: &str) -> &'a str {
        &rows.iter().find(|r| r.id == id).unwrap().value
    }

    #[test]
    fn every_row_is_there_in_a_fixed_order() {
        let rows = compose(&inputs());
        let ids: Vec<_> = rows.iter().map(|r| r.id).collect();
        assert_eq!(ids, ["version", "data", "admin", "privacy", "fan-service", "backup", "update-check"]);
    }

    #[test]
    fn sizes_and_ages_are_in_plain_words() {
        let rows = compose(&inputs());
        assert_eq!(value(&rows, "data"), "2 files, 1.4 MB.");
        assert_eq!(value(&rows, "update-check"), "2 hours ago.");
        assert_eq!(size_text(10), "10 bytes");
        assert_eq!(size_text(5 * 1024), "5 KB");
        assert_eq!(ago_text(100, 100), "just now");
        assert_eq!(ago_text(0, 60), "1 minute ago");
        assert_eq!(ago_text(0, 3 * 86400), "3 days ago");
        assert_eq!(ago_text(500, 100), "just now");
    }

    #[test]
    fn nothing_saved_and_nothing_checked_is_said_plainly() {
        let mut i = inputs();
        i.data_file_sizes.clear();
        i.last_update_check = None;
        i.backup = Backup::Never;
        let rows = compose(&i);
        assert_eq!(value(&rows, "data"), "No saved data yet.");
        assert_eq!(value(&rows, "update-check"), "Not checked yet.");
        assert_eq!(value(&rows, "backup"), "No backup made yet.");
    }

    #[test]
    fn a_backup_time_is_shown_as_given_and_no_backup_feature_is_not_called_never() {
        let mut i = inputs();
        i.backup = Backup::At("2026-12-22 09:00:00".into());
        assert_eq!(value(&compose(&i), "backup"), "2026-12-22 09:00:00.");
        i.backup = Backup::NotAvailable;
        assert_eq!(value(&compose(&i), "backup"), "Not available in this version.");
    }

    #[test]
    fn administrator_and_helper_rows_follow_the_inputs() {
        let mut i = inputs();
        i.elevated = true;
        i.fan_service_installed = true;
        let rows = compose(&i);
        assert_eq!(value(&rows, "admin"), "Running as administrator.");
        assert_eq!(value(&rows, "fan-service"), "Installed.");
    }

    #[test]
    fn the_microphone_row_names_desk_sonar_and_does_not_say_never_used() {
        let rows = compose(&inputs());
        let v = value(&rows, "privacy");
        assert!(v.contains("Desk sonar") && v.contains("only while you press Start") && v.contains("Camera: not used"), "{v}");
        assert!(!v.to_lowercase().starts_with("not used"), "{v}");
    }

    #[test]
    fn no_row_has_a_score_or_a_verdict() {
        let rows = compose(&inputs());
        for r in &rows {
            let t = format!("{} {}", r.label, r.value).to_lowercase();
            for banned in ["score", "grade", "healthy", "safe", "secure", "fps"] {
                assert!(!t.contains(banned), "{t}");
            }
        }
    }
}
