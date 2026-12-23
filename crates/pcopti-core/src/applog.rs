//! Lathe's own log: a few plain lines about what Lathe itself did and where it hit a problem.
//!
//! Each line is `YYYY-MM-DD HH:MM:SS LEVEL text` in local time, cleaned the same way as a support report before it is
//! written, so the file and any copy of it carry no user name, computer name, address or profile folder. The log stays on this
//! PC; there is no upload. It is the same file as the failed-check lines (`failure_log`), which have a time and text but no
//! level word; those read as warnings.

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

/// One line for the file, cleaned and on a single line, ending in a newline. `stamp` is "YYYY-MM-DD HH:MM:SS".
pub fn format_line(stamp: &str, level: Level, text: &str, private: &[String]) -> String {
    let one: String = text.split_whitespace().collect::<Vec<_>>().join(" ").chars().take(MAX_LINE).collect();
    format!("{stamp} {} {}\n", level.word(), redact_with(&one, private))
}

/// The lines of a log file, with `to_epoch` turning the stamp into seconds. A line whose stamp it cannot read is skipped.
/// A line with no level word (the failed-check lines) is a warning.
pub fn parse(file: &str, to_epoch: impl Fn(&str) -> Option<i64>) -> Vec<Line> {
    file.lines()
        .filter_map(|l| {
            let stamp = l.get(..19)?;
            let at = to_epoch(stamp)?;
            let rest = l.get(19..)?.strip_prefix(' ')?;
            let (first, tail) = rest.split_once(' ').unwrap_or((rest, ""));
            Some(match Level::from_word(first) {
                Some(level) => Line { at, level, text: tail.to_string() },
                None => Line { at, level: Level::Warn, text: rest.to_string() },
            })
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
pub fn copy_text(lines: &[Line], stamp: impl Fn(i64) -> String) -> String {
    let mut v: Vec<&Line> = lines.iter().collect();
    v.reverse();
    v.iter().map(|l| format!("{} {} {}\n", stamp(l.at), l.level.word(), l.text)).collect()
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

    /// A stand-in for local time: the stamp is "2026-01-01 00:00:SS" with SS the seconds.
    fn epoch(s: &str) -> Option<i64> {
        let sec: i64 = s.strip_prefix("2026-01-01 00:00:")?.parse().ok()?;
        Some(sec)
    }
    fn stamp(at: i64) -> String {
        format!("2026-01-01 00:00:{at:02}")
    }

    #[test]
    fn a_line_is_one_cleaned_line_and_parses_back() {
        let s = format_line(&stamp(10), Level::Warn, "could not open C:\\Users\\Sam\\x.json\nfor SAM-PC at 10.0.0.5", &["Sam".into(), "SAM-PC".into()]);
        assert_eq!(s.matches('\n').count(), 1);
        for bad in ["Sam", "SAM-PC", "10.0.0.5"] {
            assert!(!s.contains(bad), "{bad} in {s}");
        }
        let p = parse(&s, epoch);
        assert_eq!(p.len(), 1);
        assert_eq!((p[0].at, p[0].level), (10, Level::Warn));
    }

    #[test]
    fn failed_check_lines_without_a_level_read_as_warnings_and_junk_is_skipped() {
        let file = "2026-01-01 00:00:05 check wifi not read: it needs administrator rights\nnot a log line\n2026-01-01 00:00:07 LOUD hello\n2026-01-01 00:00:09 INFO ok\n";
        let p = parse(file, epoch);
        assert_eq!(p.len(), 3, "{p:?}");
        assert_eq!((p[0].level, p[0].text.as_str()), (Level::Warn, "check wifi not read: it needs administrator rights"));
        assert_eq!((p[1].level, p[1].text.as_str()), (Level::Warn, "LOUD hello"));
        assert_eq!((p[2].level, p[2].text.as_str()), (Level::Info, "ok"));
        assert!(format_line(&stamp(1), Level::Info, &"x".repeat(5000), &[]).len() < MAX_LINE + 40);
    }

    #[test]
    fn filter_keeps_the_level_and_time_asked_for_newest_first() {
        let lines = vec![
            Line { at: 10, level: Level::Info, text: "a".into() },
            Line { at: 20, level: Level::Warn, text: "b".into() },
            Line { at: 30, level: Level::Error, text: "c".into() },
        ];
        let texts = |v: Vec<Line>| v.iter().map(|l| l.text.clone()).collect::<Vec<_>>();
        assert_eq!(texts(filter(&lines, Level::Warn, None, 40)), ["c", "b"]);
        assert_eq!(texts(filter(&lines, Level::Info, Some(1), 20 + 3600)), ["c", "b"]);
        assert_eq!(filter(&lines, Level::Info, Some(1), 10 + 3601).len(), 2);
        assert_eq!(filter(&lines, Level::Info, Some(1), 10 + 3700).len(), 0);
        assert_eq!(filter(&lines, Level::Info, Some(1), 30 + 3601).len(), 0);
    }

    #[test]
    fn copy_text_is_oldest_first_and_trim_keeps_the_newer_lines_whole() {
        let lines = vec![
            Line { at: 30, level: Level::Error, text: "c".into() },
            Line { at: 10, level: Level::Info, text: "a".into() },
        ];
        assert_eq!(copy_text(&lines, stamp), "2026-01-01 00:00:10 INFO a\n2026-01-01 00:00:30 ERROR c\n");
        let big: String = (0..30000).map(|i| format!("2026-01-01 00:00:00 INFO line number {i}\n")).collect();
        assert!(big.len() > MAX_BYTES);
        let t = trimmed(&big);
        assert!(t.len() <= MAX_BYTES / 2 + 64 && t.ends_with("line number 29999\n"));
        assert!(parse(&t, |_| Some(0)).len() == t.lines().count(), "every kept line is whole");
        assert_eq!(trimmed("short\n"), "short\n");
    }
}
