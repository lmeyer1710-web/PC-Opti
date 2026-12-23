//! Lathe's own log: a few plain lines about what Lathe itself did and where it hit a problem.
//!
//! Each line is `time level text`, cleaned the same way as a support report before it is written, so the file and any
//! copy of it carry no user name, computer name, address or profile folder. The log stays on this PC; there is no upload.

use crate::scan::redact_with;

/// Biggest the file may grow before the older half is dropped, in bytes.
pub const MAX_BYTES: usize = 256 * 1024;
/// Longest text kept per line, in characters.
pub const MAX_LINE: usize = 400;

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, serde::Serialize)]
#[serde(rename_all = "lowercase")]
pub enum Level {
    Info,
    Warn,
    Error,
}

impl Level {
    pub fn word(self) -> &'static str {
        match self {
            Level::Info => "INFO",
            Level::Warn => "WARN",
            Level::Error => "ERROR",
        }
    }
    pub fn from_word(w: &str) -> Option<Level> {
        match w {
            "INFO" => Some(Level::Info),
            "WARN" => Some(Level::Warn),
            "ERROR" => Some(Level::Error),
            _ => None,
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq, serde::Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Line {
    /// Unix seconds.
    pub at: i64,
    pub level: Level,
    pub text: String,
}

/// One line for the file, cleaned and on a single line, ending in a newline.
pub fn format_line(at: i64, level: Level, text: &str, private: &[String]) -> String {
    let one: String = text.split_whitespace().collect::<Vec<_>>().join(" ").chars().take(MAX_LINE).collect();
    format!("{at} {} {}\n", level.word(), redact_with(&one, private))
}

/// The lines of a log file; anything that is not a line of ours is skipped.
pub fn parse(file: &str) -> Vec<Line> {
    file.lines()
        .filter_map(|l| {
            let mut it = l.splitn(3, ' ');
            let at = it.next()?.parse::<i64>().ok()?;
            let level = Level::from_word(it.next()?)?;
            Some(Line { at, level, text: it.next().unwrap_or("").to_string() })
        })
        .collect()
}

/// Lines at `min` or above, newest first, from the last `hours` hours (all of them for `None`).
pub fn filter(lines: &[Line], min: Level, hours: Option<u32>, now: i64) -> Vec<Line> {
    let mut out: Vec<Line> = lines
        .iter()
        .filter(|l| l.level >= min && hours.is_none_or(|h| now - l.at <= i64::from(h) * 3600))
        .cloned()
        .collect();
    out.reverse();
    out
}

/// The text to copy: the filtered lines, oldest first, as they are in the file. They were cleaned when written.
pub fn copy_text(lines: &[Line]) -> String {
    let mut v: Vec<&Line> = lines.iter().collect();
    v.reverse();
    v.iter().map(|l| format!("{} {} {}\n", l.at, l.level.word(), l.text)).collect()
}

/// What to keep when the file is over `MAX_BYTES`: the newer half, starting at a line boundary.
pub fn trimmed(file: &str) -> String {
    if file.len() <= MAX_BYTES {
        return file.to_string();
    }
    let mut cut = file.len() - MAX_BYTES / 2;
    while !file.is_char_boundary(cut) {
        cut += 1;
    }
    match file[cut..].find('\n') {
        Some(n) => file[cut + n + 1..].to_string(),
        None => String::new(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_line_is_one_cleaned_line_and_parses_back() {
        let s = format_line(100, Level::Warn, "could not open C:\\Users\\Sam\\x.json\nfor SAM-PC at 10.0.0.5", &["Sam".into(), "SAM-PC".into()]);
        assert_eq!(s.matches('\n').count(), 1);
        for bad in ["Sam", "SAM-PC", "10.0.0.5"] {
            assert!(!s.contains(bad), "{bad} in {s}");
        }
        let p = parse(&s);
        assert_eq!(p.len(), 1);
        assert_eq!((p[0].at, p[0].level), (100, Level::Warn));
    }

    #[test]
    fn a_long_line_is_cut_and_junk_lines_are_skipped() {
        assert!(format_line(1, Level::Info, &"x".repeat(5000), &[]).len() < MAX_LINE + 40);
        assert_eq!(parse("not a log line\n12 LOUD hello\nx 12 INFO a\n5 INFO ok\n").len(), 1);
    }

    #[test]
    fn filter_keeps_the_level_and_time_asked_for_newest_first() {
        let lines = vec![
            Line { at: 10, level: Level::Info, text: "a".into() },
            Line { at: 20, level: Level::Warn, text: "b".into() },
            Line { at: 30, level: Level::Error, text: "c".into() },
        ];
        assert_eq!(filter(&lines, Level::Warn, None, 40).iter().map(|l| l.text.as_str()).collect::<Vec<_>>(), ["c", "b"]);
        assert_eq!(filter(&lines, Level::Info, Some(1), 20 + 3600).iter().map(|l| l.text.as_str()).collect::<Vec<_>>(), ["c", "b"]);
        assert_eq!(filter(&lines, Level::Info, Some(1), 10 + 3601).len(), 2);
    }

    #[test]
    fn copy_text_is_oldest_first_and_trim_keeps_the_newer_lines_whole() {
        let lines = vec![
            Line { at: 30, level: Level::Error, text: "c".into() },
            Line { at: 10, level: Level::Info, text: "a".into() },
        ];
        assert_eq!(copy_text(&lines), "10 INFO a\n30 ERROR c\n");
        let big: String = (0..30000).map(|i| format!("{i} INFO line number {i}\n")).collect();
        assert!(big.len() > MAX_BYTES);
        let t = trimmed(&big);
        assert!(t.len() <= MAX_BYTES / 2 + 64 && t.ends_with("29999 INFO line number 29999\n"));
        assert!(parse(&t).len() == t.lines().count(), "every kept line is whole");
        assert_eq!(trimmed("short\n"), "short\n");
    }
}
