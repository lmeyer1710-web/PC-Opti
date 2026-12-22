//! Page file and commit limit, read-only. Shows RAM, how the page file is set (managed by Windows,
//! fixed sizes, or off) and how much of the commit limit is used. Nothing here changes a setting
//! or resizes anything, and nothing claims a cause for a crash: the one warning is a plain fact
//! about the figures (commit use over 90% of the limit) with Microsoft's own wording of the risk.

use serde::Serialize;

/// Commit use above this share of the limit gets the warning.
pub const WARN_PERCENT: f64 = 90.0;

/// The only warning text. It states what Windows can do, not what happened on this PC.
pub const WARNING: &str = "Windows can't always grow the page file in time. Commit use is above 90% of the commit limit.";

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub enum Mode {
    /// Windows chooses the size.
    SystemManaged,
    /// At least one drive has a size set by the user.
    Fixed,
    /// No page file at all.
    Off,
    /// The setting could not be read.
    Unknown,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct PageFile {
    /// "C:\pagefile.sys", or "All drives" for the automatic entry.
    pub path: String,
    pub managed: bool,
    /// Megabytes; None while Windows manages it.
    pub initial_mb: Option<u64>,
    pub max_mb: Option<u64>,
}

#[derive(Clone, Debug, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct PageFileView {
    /// The RAM Windows can use (some installed RAM is reserved), so the screen says "RAM Windows can use".
    pub ram_bytes: u64,
    pub commit_used: u64,
    pub commit_limit: u64,
    /// None when the limit is unknown or zero.
    pub commit_percent: Option<f64>,
    pub mode: Mode,
    pub files: Vec<PageFile>,
    pub warning: Option<String>,
    /// Plain facts the screen can show next to the figures.
    pub notes: Vec<String>,
}

/// Reads one `PagingFiles` line: "C:\pagefile.sys 1024 4096", "C:\pagefile.sys 0 0" (Windows
/// chooses) or "?:\pagefile.sys" (automatic on every drive). Paths may hold spaces, so the two
/// numbers are taken from the right.
pub fn parse_entry(line: &str) -> Option<PageFile> {
    let line = line.trim();
    if line.is_empty() {
        return None;
    }
    let parts: Vec<&str> = line.split_whitespace().collect();
    let n = parts.len();
    let sizes = if n >= 3 { parts[n - 2].parse::<u64>().ok().zip(parts[n - 1].parse::<u64>().ok()) } else { None };
    let path = match sizes {
        Some(_) => parts[..n - 2].join(" "),
        None => line.to_string(),
    };
    if path.starts_with("?:") {
        return Some(PageFile { path: "All drives".into(), managed: true, initial_mb: None, max_mb: None });
    }
    match sizes {
        Some((0, 0)) | None => Some(PageFile { path, managed: true, initial_mb: None, max_mb: None }),
        Some((i, m)) => Some(PageFile { path, managed: false, initial_mb: Some(i), max_mb: Some(m) }),
    }
}

/// `paging_files` is the `PagingFiles` registry value, or None when it could not be read.
pub fn build(ram_bytes: u64, commit_used: u64, commit_limit: u64, paging_files: Option<&[String]>) -> PageFileView {
    let files: Vec<PageFile> = paging_files.map(|v| v.iter().filter_map(|l| parse_entry(l)).collect()).unwrap_or_default();
    let mode = match paging_files {
        None => Mode::Unknown,
        Some(_) if files.is_empty() => Mode::Off,
        Some(_) if files.iter().any(|f| !f.managed) => Mode::Fixed,
        Some(_) => Mode::SystemManaged,
    };
    let commit_percent = (commit_limit > 0).then(|| (commit_used as f64 / commit_limit as f64 * 1000.0).round() / 10.0);
    let warning = commit_percent.filter(|p| *p > WARN_PERCENT).map(|_| WARNING.to_string());
    let mut notes = Vec::new();
    match mode {
        Mode::Off => notes.push("The page file is off.".to_string()),
        Mode::Unknown => notes.push("The page file setting could not be read.".to_string()),
        _ => {}
    }
    if commit_limit == 0 {
        notes.push("The commit limit could not be read.".to_string());
    }
    PageFileView { ram_bytes, commit_used, commit_limit, commit_percent, mode, files, warning, notes }
}

#[cfg(test)]
mod tests {
    use super::*;

    const GB: u64 = 1 << 30;
    fn v(lines: &[&str]) -> Vec<String> {
        lines.iter().map(|s| s.to_string()).collect()
    }

    #[test]
    fn system_managed_is_automatic_or_zero_sizes() {
        let a = build(16 * GB, 8 * GB, 40 * GB, Some(&v(&["?:\\pagefile.sys"])));
        assert_eq!(a.mode, Mode::SystemManaged);
        assert_eq!(a.files[0].path, "All drives");
        let b = build(16 * GB, 8 * GB, 40 * GB, Some(&v(&["C:\\pagefile.sys 0 0"])));
        assert_eq!(b.mode, Mode::SystemManaged);
        assert_eq!(b.files[0].initial_mb, None);
    }

    #[test]
    fn a_small_fixed_page_file_shows_its_sizes_and_no_warning_below_the_line() {
        let r = build(8 * GB, 6 * GB, 10 * GB, Some(&v(&["C:\\pagefile.sys 1024 2048"])));
        assert_eq!(r.mode, Mode::Fixed);
        assert_eq!((r.files[0].initial_mb, r.files[0].max_mb), (Some(1024), Some(2048)));
        assert_eq!(r.commit_percent, Some(60.0));
        assert!(r.warning.is_none());
    }

    #[test]
    fn a_disabled_page_file_is_a_plain_fact_not_a_warning() {
        let r = build(16 * GB, 4 * GB, 16 * GB, Some(&[]));
        assert_eq!(r.mode, Mode::Off);
        assert!(r.warning.is_none());
        assert!(r.notes.iter().any(|n| n == "The page file is off."));
    }

    #[test]
    fn the_warning_needs_commit_use_over_ninety_percent() {
        let at = build(16 * GB, 9 * GB, 10 * GB, Some(&v(&["?:\\pagefile.sys"])));
        assert_eq!(at.commit_percent, Some(90.0));
        assert!(at.warning.is_none(), "exactly 90% is not over 90%");
        let over = build(16 * GB, 9 * GB + GB / 10, 10 * GB, Some(&v(&["?:\\pagefile.sys"])));
        assert_eq!(over.warning.as_deref(), Some(WARNING));
    }

    #[test]
    fn the_warning_makes_no_claim_about_a_crash_or_a_fix() {
        let w = WARNING.to_lowercase();
        for banned in ["crash", "will fail", "caused", "increase", "resize", "fix"] {
            assert!(!w.contains(banned), "{banned}");
        }
    }

    #[test]
    fn unreadable_figures_are_unknown_not_zero() {
        let r = build(16 * GB, 1, 0, None);
        assert_eq!(r.mode, Mode::Unknown);
        assert_eq!(r.commit_percent, None);
        assert!(r.warning.is_none());
        assert_eq!(r.notes.len(), 2);
    }

    #[test]
    fn paths_with_spaces_and_odd_lines_parse() {
        let p = parse_entry("D:\\My Files\\pagefile.sys 2048 4096").unwrap();
        assert_eq!(p.path, "D:\\My Files\\pagefile.sys");
        assert_eq!(p.initial_mb, Some(2048));
        assert!(parse_entry("   ").is_none());
        // A path with no sizes is left to Windows.
        assert!(parse_entry("E:\\pagefile.sys").unwrap().managed);
    }
}
