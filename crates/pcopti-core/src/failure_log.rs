//! One readable line in Lathe's log for every check that could not be read.
//!
//! The line says which check and why, in plain words, on one line. Never a stack trace, never a raw
//! error text from Windows, never a person's user name. The log is a local file; nothing is sent.

use crate::scan::{FactFile, FactState};

/// Longest a log line may be. A longer reason is cut and ends with "...".
pub const MAX_LINE: usize = 200;
/// The log keeps about this much text; older lines go first.
pub const MAX_LOG_BYTES: usize = 100_000;

/// Why a check was not read, from the state the collector recorded. `None` for a fact that was read.
pub fn reason(state: FactState) -> Option<&'static str> {
    match state {
        FactState::Ok | FactState::NotSet => None,
        FactState::Denied => Some("it needs administrator rights"),
        FactState::Unsupported => Some("this Windows does not have it"),
        FactState::Timeout => Some("Windows did not answer in time"),
        FactState::Error => Some("Windows gave an answer Lathe could not read"),
    }
}

/// Makes any text safe for one log line: the first line only, no stack frames, the user's name in a profile
/// path replaced, and cut to `MAX_LINE`.
pub fn clean(text: &str) -> String {
    let first = text.lines().map(str::trim).find(|l| !l.is_empty() && !is_frame(l)).unwrap_or("");
    // Profile names first, then addresses, e-mail and the like: a log line is local, but it gets pasted into reports.
    let mut out = hide_user(&crate::scan::redact(first));
    if out.chars().count() > MAX_LINE {
        out = out.chars().take(MAX_LINE - 3).collect::<String>() + "...";
    }
    out
}

fn is_frame(l: &str) -> bool {
    l.starts_with("at ") || l.starts_with("--- End of") || l.contains("stack backtrace") || l.starts_with("0x") || l.contains(".rs:")
}

/// "C:\Users\louis\Desktop" becomes "C:\Users\<you>\Desktop". Case-insensitive on "users", both slash kinds.
/// The name ends at the next slash, so a folder name with a space is hidden whole.
fn hide_user(s: &str) -> String {
    let lower = s.to_ascii_lowercase();
    let mut out = String::new();
    let mut i = 0;
    loop {
        let hit = ["\\users\\", "/users/"].iter().filter_map(|m| lower[i..].find(m).map(|p| (p, m.len()))).min();
        let Some((p, len)) = hit else { break };
        let start = i + p + len;
        out.push_str(&s[i..start]);
        let end = s[start..].find(['\\', '/', '"', '\'']).map_or(s.len(), |e| start + e);
        out.push_str("<you>");
        i = end;
    }
    out.push_str(&s[i..]);
    out
}

/// "check disk.health: it needs administrator rights". One line per fact that was not read.
pub fn lines(file: &FactFile) -> Vec<String> {
    let mut out: Vec<String> = Vec::new();
    for f in &file.facts {
        if let Some(r) = reason(f.state) {
            let l = format!("check {} not read: {r}", clean(&f.id));
            if !out.contains(&l) {
                out.push(l);
            }
        }
    }
    out
}

/// The log text after adding `new` lines stamped `stamp` ("2026-12-22 08:00:00"). Keeps the newest lines
/// within `MAX_LOG_BYTES`. Every line ends with a newline.
pub fn append(existing: &str, stamp: &str, new: &[String]) -> String {
    let mut text = existing.to_string();
    if !text.is_empty() && !text.ends_with('\n') {
        text.push('\n');
    }
    for l in new {
        text.push_str(&format!("{stamp} {}\n", clean(l)));
    }
    if text.len() > MAX_LOG_BYTES {
        let mut cut = text.len() - MAX_LOG_BYTES;
        while !text.is_char_boundary(cut) {
            cut += 1;
        }
        // Drop the partly cut first line too.
        let rest = &text[cut..];
        text = rest.split_once('\n').map_or(String::new(), |(_, r)| r.to_string());
    }
    text
}

#[cfg(test)]
mod tests {
    #[test]
    fn a_non_ascii_letter_before_the_users_folder_does_not_shift_the_hiding() {
        // "İ" lowercases to more bytes than it has, which used to move the cut and leak part of the name.
        let out = hide_user("İİ C:\\Users\\louis\\Desktop and Ünï C:\\USERS\\Zoë Müller\\x");
        assert!(!out.contains("louis") && !out.contains("Zo") && !out.contains("ller"), "{out}");
        assert!(out.contains("Users\\<you>\\Desktop") && out.contains("USERS\\<you>\\x"), "{out}");
    }

    use super::*;

    fn file(json: serde_json::Value) -> FactFile {
        serde_json::from_value(serde_json::json!({"format":"lathe-facts","version":1,"facts":json})).unwrap()
    }

    #[test]
    fn each_state_that_was_not_read_has_its_own_plain_reason() {
        assert_eq!(reason(FactState::Ok), None);
        assert_eq!(reason(FactState::NotSet), None);
        let all = [FactState::Denied, FactState::Unsupported, FactState::Timeout, FactState::Error];
        let texts: Vec<_> = all.iter().map(|s| reason(*s).unwrap()).collect();
        for (i, a) in texts.iter().enumerate() {
            assert!(!a.is_empty() && !a.contains("Exception"));
            assert!(texts[i + 1..].iter().all(|b| a != b));
        }
    }

    #[test]
    fn a_failed_check_is_one_readable_line_and_read_ones_are_silent() {
        let f = file(serde_json::json!([
            {"id":"disk.health","state":"denied","value":null},
            {"id":"sys.tpm.present","state":"ok","value":true},
            {"id":"boot.time","state":"not_set","value":null},
            {"id":"disk.health","state":"denied","value":null},
            {"id":"net.dns","state":"timeout","value":null}
        ]));
        assert_eq!(
            lines(&f),
            ["check disk.health not read: it needs administrator rights", "check net.dns not read: Windows did not answer in time"]
        );
    }

    #[test]
    fn stack_traces_collapse_to_the_first_real_line() {
        let trace = "Access is denied.\n   at System.Management.Foo()\n   at Bar() in C:\\x\\y.cs:line 4";
        assert_eq!(clean(trace), "Access is denied.");
        assert_eq!(clean("   at Foo()\nthread 'main' panicked"), "thread 'main' panicked");
        assert_eq!(clean("src/main.rs:12 broke"), "");
    }

    #[test]
    fn the_users_name_never_reaches_the_log() {
        assert_eq!(clean(r"Cannot read C:\Users\louis\AppData\x.json now"), r"Cannot read C:\Users\<you>\AppData\x.json now");
        assert_eq!(clean(r"C:\USERS\Jo Smith\x"), r"C:\USERS\<you>\x");
        assert_eq!(clean("C:/Users/louis/x and /users/amy/y"), "C:/Users/<you>/x and /users/<you>/y");
    }

    #[test]
    fn a_long_reason_is_cut_with_dots() {
        let c = clean(&"x".repeat(500));
        assert_eq!(c.chars().count(), MAX_LINE);
        assert!(c.ends_with("..."));
    }

    #[test]
    fn the_log_keeps_the_newest_lines_within_its_size() {
        let mut log = String::new();
        for i in 0..3000 {
            log = append(&log, "2026-12-22 08:00:00", &[format!("check n{i} not read: it needs administrator rights")]);
        }
        assert!(log.len() <= MAX_LOG_BYTES);
        assert!(log.ends_with("check n2999 not read: it needs administrator rights\n"));
        assert!(log.lines().all(|l| l.starts_with("2026-12-22 08:00:00 check n")), "no half lines");
        assert!(!log.contains("check n0 "));
    }
}
