//! A support report the person can copy or save and give to someone who is helping them (a forum, a friend, the
//! maker's support). It is built only from what the scan found, never sent anywhere by Lathe, and passed through
//! `redact` as a last safety net.
//!
//! What is in it: the findings (title, one line, why, evidence lines, state), what could not be checked, and what
//! Lathe changed. What is not: the raw facts, anything Claude wrote, the text sent to Claude, network names
//! (already `network-N`), and anything `redact` recognises as personal.
//!
//! `redact` is a net, not a promise. It catches the common cases below and nothing it cannot recognise, so the
//! screen tells the person to read the report before sharing it.

use super::view::ScanReportView;

/// Replaces what looks like personal data. Recognised: the user-name part of a profile path (`C:\Users\<name>\`,
/// `C:\Documents and Settings\<name>\`, also written with doubled backslashes as JSON does; the name may hold spaces
/// and commas, so it runs to the next separator, quote or line end and can swallow a word that follows), the host
/// name of a `\\host\share` path, email addresses, IPv4 addresses (every part 0 to 255; a port, `/24` prefix or
/// `key=` in front does not hide it), IPv6 addresses, and MAC addresses (six hex pairs with `:` or `-`, three dotted
/// groups of four, or twelve bare hex digits that mix letters and digits). A version number whose four parts all
/// happen to be 255 or lower, such as `1.2.3.4`, is also replaced: losing a version is better than leaking an address.
///
/// Not recognised: a `DOMAIN\user` sign-in name and any other personal name. The report says so.
pub fn redact(text: &str) -> String {
    redact_tokens(&redact_unc_hosts(&redact_profile_paths(text)))
}

/// `C:\Users\<name>`, `C:\Documents and Settings\<name>` and `/Users/<name>`, any case, with one or more
/// separator characters between the parts (JSON writes a backslash twice).
fn redact_profile_paths(text: &str) -> String {
    const PARENTS: [&str; 2] = ["users", "documents and settings"];
    let mut out = String::with_capacity(text.len());
    let mut rest = text;
    loop {
        let lower = rest.to_ascii_lowercase();
        let b = lower.as_bytes();
        let sep = |c: u8| c == b'\\' || c == b'/';
        // The earliest `<sep>+<parent><sep>+` in the text.
        let mut best: Option<usize> = None; // where the name starts
        let mut i = 0;
        while i < b.len() {
            if sep(b[i]) {
                for parent in &PARENTS {
                    let start = i + 1;
                    let mut k = start;
                    while k < b.len() && sep(b[k]) {
                        k += 1;
                    }
                    if lower[k..].starts_with(parent) {
                        let mut m = k + parent.len();
                        if m < b.len() && sep(b[m]) {
                            while m < b.len() && sep(b[m]) {
                                m += 1;
                            }
                            best = Some(m);
                            break;
                        }
                    }
                }
                if best.is_some() {
                    break;
                }
            }
            i += 1;
        }
        let Some(name_start) = best else { break };
        out.push_str(&rest[..name_start]);
        let tail = &rest[name_start..];
        let end = tail.find(|c: char| matches!(c, '\\' | '/' | '\n' | '\r' | '"' | '\'' | ';')).unwrap_or(tail.len());
        // Public, Default and All Users are not a person's name.
        let name = &tail[..end];
        let keep = ["public", "default", "default user", "all users"].contains(&name.to_ascii_lowercase().as_str());
        out.push_str(if keep || name.is_empty() { name } else { "<user>" });
        rest = &tail[end..];
    }
    out.push_str(rest);
    out
}

/// `\\host\share` (or JSON's `\\\\host\\share`): the host is a computer name. A path like `C:\\Users` has a
/// colon in front of its double backslash and is not touched.
fn redact_unc_hosts(text: &str) -> String {
    let mut out = String::with_capacity(text.len());
    let mut prev: Option<char> = None;
    let mut it = text.char_indices().peekable();
    while let Some((i, c)) = it.next() {
        let starts_unc = c == '\\' && prev.is_none_or(|p| p.is_whitespace() || matches!(p, '"' | '\'' | '(' | '[' | '=' | ',' | ';' | '<'));
        if starts_unc {
            let slashes = text[i..].bytes().take_while(|&b| b == b'\\').count();
            if slashes == 2 || slashes == 4 {
                let host_start = i + slashes;
                let host_len = text[host_start..].find(|ch: char| matches!(ch, '\\' | '/' | '"' | '\'') || ch.is_whitespace()).unwrap_or(text.len() - host_start);
                if host_len > 0 {
                    out.push_str(&text[i..host_start]);
                    out.push_str("<host>");
                    let skip_to = host_start + host_len;
                    while it.peek().is_some_and(|&(j, _)| j < skip_to) {
                        it.next();
                    }
                    prev = Some('>');
                    continue;
                }
            }
        }
        out.push(c);
        prev = Some(c);
    }
    out
}

/// Finds addresses inside runs of `[0-9A-Fa-f.:-]` and emails inside whitespace-separated tokens, so a port,
/// `/24`, `key=`, backslashes or brackets next to an address do not hide it.
fn redact_tokens(text: &str) -> String {
    let mut out = String::with_capacity(text.len());
    let mut rest = text;
    while !rest.is_empty() {
        // Whitespace passes through; a word is everything up to the next whitespace.
        let ws = rest.find(|c: char| !c.is_whitespace()).unwrap_or(rest.len());
        out.push_str(&rest[..ws]);
        rest = &rest[ws..];
        if rest.is_empty() {
            break;
        }
        let end = rest.find(char::is_whitespace).unwrap_or(rest.len());
        out.push_str(&redact_word(&rest[..end]));
        rest = &rest[end..];
    }
    out
}

fn redact_word(word: &str) -> String {
    let core = word.trim_matches(|c: char| matches!(c, ',' | ';' | '(' | ')' | '[' | ']' | '"' | '\'' | '<' | '>' | '.'));
    if !core.is_empty() && is_email(core) {
        return word.replacen(core, "<email>", 1);
    }
    // Address runs: split the word wherever a character is not part of an address.
    let mut out = String::with_capacity(word.len());
    let mut run = String::new();
    let flush = |run: &mut String, out: &mut String| {
        if !run.is_empty() {
            out.push_str(&redact_run(run));
            run.clear();
        }
    };
    for c in word.chars() {
        if c.is_ascii_hexdigit() || matches!(c, '.' | ':' | '-') {
            run.push(c);
        } else {
            flush(&mut run, &mut out);
            out.push(c);
        }
    }
    flush(&mut run, &mut out);
    out
}

/// What kind of address a candidate is, with a `:port` after it left out.
fn address_tag(core: &str) -> Option<(&'static str, usize)> {
    // A `:port` after an IPv4 address or a dotted MAC.
    let (addr, port) = match core.rsplit_once(':') {
        Some((a, p)) if (is_ipv4(a) || is_mac(a)) && !p.is_empty() && p.len() <= 5 && p.bytes().all(|b| b.is_ascii_digit()) => (a, core.len() - a.len()),
        _ => (core, 0),
    };
    let tag = if is_ipv4(addr) || is_ipv6(addr) {
        "<ip>"
    } else if is_mac(addr) {
        "<mac>"
    } else {
        return None;
    };
    Some((tag, port))
}

/// One run of address characters. Leading and trailing `.`, `:` and `-` stay (they are punctuation around it).
/// An address can be glued to hex-looking text through a `-` or `:` (`a-aa:bb:...`), so every piece of the run that
/// starts after such a character is tried too, longest first.
fn redact_run(run: &str) -> String {
    if run.len() > 96 {
        return run.to_string();
    }
    let starts: Vec<usize> = std::iter::once(0).chain(run.char_indices().filter(|(_, c)| matches!(c, '-' | ':' | '.')).map(|(i, _)| i + 1)).filter(|&i| i < run.len()).collect();
    let mut out = String::new();
    let mut at = 0;
    while at < run.len() {
        let mut hit = None;
        'find: for &st in starts.iter().filter(|&&s| s >= at) {
            let tail = &run[st..];
            let core = tail.trim_end_matches(|c: char| matches!(c, '.' | ':' | '-'));
            // Longest first: shorten the end at each separator.
            let mut ends: Vec<usize> = vec![core.len()];
            ends.extend(core.char_indices().filter(|(_, c)| matches!(c, '-' | ':')).map(|(i, _)| i));
            // A full stop that ends a sentence right before a port (`1.2.3.4.:80`).
            ends.extend(core.match_indices(".:").map(|(i, _)| i));
            ends.sort_unstable_by(|a, b| b.cmp(a));
            for e in ends {
                let cand = &core[..e];
                if cand.is_empty() || cand.starts_with(|c: char| matches!(c, '.' | ':' | '-')) {
                    continue;
                }
                if let Some((tag, port)) = address_tag(cand) {
                    hit = Some((st, st + cand.len() - port, tag, st + cand.len()));
                    break 'find;
                }
            }
        }
        match hit {
            Some((st, addr_end, tag, end)) => {
                out.push_str(&run[at..st]);
                out.push_str(tag);
                out.push_str(&run[addr_end..end]);
                at = end;
            }
            None => {
                out.push_str(&run[at..]);
                break;
            }
        }
    }
    out
}

fn is_email(s: &str) -> bool {
    let Some((local, domain)) = s.split_once('@') else { return false };
    !local.is_empty() && domain.contains('.') && !domain.starts_with('.') && !domain.ends_with('.') && !domain.contains('@')
}

fn is_ipv4(s: &str) -> bool {
    let parts: Vec<&str> = s.split('.').collect();
    parts.len() == 4 && parts.iter().all(|p| !p.is_empty() && p.len() <= 3 && p.bytes().all(|b| b.is_ascii_digit()) && p.parse::<u16>().is_ok_and(|n| n <= 255))
}

/// Eight groups of one to four hex digits, or fewer with one `::`. Needs a `::` or all eight groups, so a clock time
/// such as `12:34:56` is not one.
fn is_ipv6(s: &str) -> bool {
    if !s.contains(':') || s.matches("::").count() > 1 || s.contains(":::") {
        return false;
    }
    let groups: Vec<&str> = s.split(':').collect();
    let ok = |g: &&str| g.is_empty() || (g.len() <= 4 && g.bytes().all(|b| b.is_ascii_hexdigit()));
    if !groups.iter().all(ok) {
        return false;
    }
    let filled = groups.iter().filter(|g| !g.is_empty()).count();
    if s.contains("::") {
        filled <= 7 && s.len() >= 3
    } else {
        groups.len() == 8 && filled == 8
    }
}

fn is_mac(s: &str) -> bool {
    let hex = |p: &str, n: usize| p.len() == n && p.bytes().all(|b| b.is_ascii_hexdigit());
    for sep in [':', '-'] {
        let parts: Vec<&str> = s.split(sep).collect();
        if parts.len() == 6 && parts.iter().all(|p| hex(p, 2)) {
            return true;
        }
    }
    let dotted: Vec<&str> = s.split('.').collect();
    if dotted.len() == 3 && dotted.iter().all(|p| hex(p, 4)) {
        return true;
    }
    // Twelve bare hex digits that mix letters and digits (an all-digit run is far more likely a date or a number).
    hex(s, 12) && s.bytes().any(|b| b.is_ascii_digit()) && s.bytes().any(|b| b.is_ascii_alphabetic())
}

/// Replaces each of `private` (a user name, the computer name, a serial number, a network name the caller knows)
/// wherever it appears, ignoring case, letter by letter (so an unusual letter such as `İ` or `ẞ` earlier in the text
/// cannot switch the removal off). A word of 4 or more characters is replaced anywhere; a word of 2 or 3 characters
/// only as a whole word, so `Win` does not cut into `Windows`; a single character is skipped, since replacing
/// it would wreck the text and hide nothing.
/// Removes private words (user, PC and domain names) and then the usual personal data (paths, addresses).
pub fn redact_with(text: &str, private: &[String]) -> String {
    redact(&redact_known(text, private))
}

fn redact_known(text: &str, private: &[String]) -> String {
    let fold = |c: char| {
        let mut l = c.to_lowercase();
        match (l.next(), l.next()) {
            (Some(x), None) => x,
            _ => c,
        }
    };
    let mut out = text.to_string();
    // Longest first, so `LOUIS-PC` goes whole and does not leave `-PC` behind when `Louis` is also private.
    let mut words: Vec<&str> = private.iter().map(|w| w.trim()).filter(|w| w.chars().count() >= 2).collect();
    words.sort_by_key(|w| std::cmp::Reverse(w.chars().count()));
    for word in words {
        let w: Vec<char> = word.chars().map(fold).collect();
        let anywhere = w.len() >= 4;
        let chars: Vec<(usize, char)> = out.char_indices().collect();
        let mut result = String::with_capacity(out.len());
        let mut i = 0;
        let mut last = 0; // byte index copied so far
        while i + w.len() <= chars.len() {
            let hit = chars[i..i + w.len()].iter().zip(&w).all(|((_, c), x)| fold(*c) == *x);
            let bounded = anywhere
                || ((i == 0 || !chars[i - 1].1.is_alphanumeric()) && (i + w.len() == chars.len() || !chars[i + w.len()].1.is_alphanumeric()));
            if hit && bounded {
                result.push_str(&out[last..chars[i].0]);
                result.push_str("<private>");
                let next = i + w.len();
                last = if next < chars.len() { chars[next].0 } else { out.len() };
                i = next;
            } else {
                i += 1;
            }
        }
        result.push_str(&out[last..]);
        out = result;
    }
    out
}

/// Any piece of text on its way into a report: personal names the caller knows removed, then addresses, e-mail and
/// profile paths. Shared by the support report and the saved report so both are cleaned the same way.
pub fn clean(text: &str, private: &[String]) -> String {
    redact(&redact_known(text, private))
}

/// The report as plain text, already redacted. `private` is what the caller knows to be personal on this PC
/// (Windows user name, computer name, and so on); each is removed wherever it appears, on top of the pattern checks.
pub fn support_report(view: &ScanReportView, app_version: &str, private: &[String]) -> String {
    let mut t = String::new();
    t.push_str(&format!("Lathe support report\nMade by Lathe {app_version} for the scan of {}.\n", view.scanned_at));
    t.push_str("Lathe did not send this anywhere; it exists because you chose to copy or save it.\n");
    t.push_str("Left out: network names (shown as network-N), your Windows user name, e-mail, IP and MAC addresses, the raw scan, and anything Claude wrote. Names of two letters or more that you or Windows told Lathe are private are removed too, but a short one only when it stands alone. A sign-in name such as DOMAIN\\user is not recognised, so read this before you share it.\n");
    t.push_str("A finding is a reason to look, not proof of a cause.\n\n");
    t.push_str(&format!("Findings: {}\n", view.findings.len()));
    for (i, f) in view.findings.iter().enumerate() {
        t.push_str(&format!("\n{}. [{}] {}\n   {}\n   Why: {}\n", i + 1, f.severity, f.title, f.line, f.why));
        if !f.evidence.is_empty() {
            t.push_str(&format!("   Evidence: {}\n", f.evidence.join("; ")));
        }
        t.push_str(&format!("   State: {}\n", f.state));
        for c in &f.changes {
            t.push_str(&format!("   Change offered or made: {} {} from {} to {}\n", c.kind, c.target, c.from, c.to));
        }
    }
    t.push_str(&format!("\nChecked and fine: {}\n", view.passed));
    if let Some(n) = view.wifi_drops {
        t.push_str(&format!("Wi-Fi drops seen: {n}\n"));
    }
    if let Some(n) = view.blue_screens {
        t.push_str(&format!("Blue screens seen: {n}\n"));
    }
    if !view.unchecked.is_empty() {
        t.push_str(&format!("\nNot checked ({}):\n", view.unchecked.len()));
        for u in &view.unchecked {
            t.push_str(&format!("- {}: {}\n", u.what, u.reason));
        }
    }
    if !view.changes.is_empty() {
        t.push_str("\nChanges Lathe made:\n");
        for c in &view.changes {
            t.push_str(&format!("- {}: {}\n", c.when, c.what));
        }
    }
    redact(&redact_known(&t, private))
}

#[cfg(test)]
mod tests {
    use super::super::view::{ChangeView, FindingView, NoteView, ScanReportView};
    use super::*;

    #[test]
    fn profile_paths_lose_the_user_name_but_keep_shared_folders() {
        assert_eq!(redact(r"C:\Users\Louis\AppData\Roaming\x.log"), r"C:\Users\<user>\AppData\Roaming\x.log");
        assert_eq!(redact(r"c:\USERS\Jo Smith\Desktop and C:\Users\Public\Documents"), r"c:\USERS\<user>\Desktop and C:\Users\Public\Documents");
        assert_eq!(redact("/Users/ana/file"), "/Users/<user>/file");
        assert_eq!(redact(r"C:\Users\Louis"), r"C:\Users\<user>");
        assert_eq!(redact(r"D:\Games\Users\"), r"D:\Games\Users\");
    }

    #[test]
    fn emails_ips_and_macs_are_replaced() {
        assert_eq!(redact("mail me at a.b@example.com, thanks"), "mail me at <email>, thanks");
        assert_eq!(redact("gateway 192.168.1.1 answered"), "gateway <ip> answered");
        assert_eq!(redact("(10.0.0.255)"), "(<ip>)");
        assert_eq!(redact("adapter AA:BB:cc:01:02:03 and aa-bb-cc-01-02-03"), "adapter <mac> and <mac>");
    }

    #[test]
    fn every_leak_the_tester_found_is_closed() {
        // IPv4 with a port, after = or :, with a prefix, inside a UNC path.
        assert_eq!(redact("up 192.168.1.77:8080 ok"), "up <ip>:8080 ok");
        assert_eq!(redact("ip=192.168.1.78 gateway:192.168.1.82 net 192.168.1.79/24"), "ip=<ip> gateway:<ip> net <ip>/24");
        assert_eq!(redact(r"\\192.168.1.80\share"), r"\\<host>\share");
        assert_eq!(redact("[192.168.1.81]"), "[<ip>]");
        // IPv6, with and without `::`.
        assert_eq!(redact("fe80::1c2b:3d4e:5f60:7182 and 2001:db8:85a3::8a2e:370:7334"), "<ip> and <ip>");
        assert_eq!(redact("2001:0db8:85a3:0000:0000:8a2e:0370:7334"), "<ip>");
        // MACs: dotted, bare, after =.
        assert_eq!(redact("aabb.cc01.0203"), "<mac>");
        assert_eq!(redact("aabbcc010203"), "<mac>");
        assert_eq!(redact("mac=aa:bb:cc:01:02:04"), "mac=<mac>");
        // JSON-escaped and legacy profile paths, a comma in the name, a UNC computer name.
        assert_eq!(redact(r"C:\\Users\\Louis\\x"), r"C:\\Users\\<user>\\x");
        assert_eq!(redact(r"C:\Documents and Settings\Louis\x"), r"C:\Documents and Settings\<user>\x");
        assert_eq!(redact(r"C:\Users\Louis,Meyer\x"), r"C:\Users\<user>\x");
        assert_eq!(redact(r"\\LOUIS-PC\share and \\\\LOUIS-PC\\share"), r"\\<host>\share and \\\\<host>\\share");
        // Not over-eager: times, dates, hashes and ordinary words survive; `C:\\Users` is not a UNC host.
        for keep in ["at 12:34:56 on 2026-12-22", "build 26200.7309", "id 202612221200", "sha deadbeefcafe0123456789ab", r"C:\\Windows\\System32", "a-b-c", "fixed in 1.2.3"] {
            assert_eq!(redact(keep), keep, "{keep}");
        }
    }

    #[test]
    fn private_words_match_letter_by_letter_and_whole_word_when_short() {
        // The tester's probes: an unusual letter earlier in the text no longer turns the removal off.
        assert_eq!(redact_known("ß and ẞ then LOUIS", &["Louis".into()]), "ß and ẞ then <private>");
        assert_eq!(redact_known("hostile İ first then Louis and LOUIS-PC", &["Louis".into(), "LOUIS-PC".into()]), "hostile İ first then <private> and <private>");
        // A short word only on its own: `Win` stays inside `Windows`; `Jo` and `Al` are removed as words.
        assert_eq!(redact_known("Windows and Win", &["Win".into()]), "Windows and <private>");
        assert_eq!(redact_known("Jo said hi to Joan", &["Jo".into()]), "<private> said hi to Joan");
        assert_eq!(redact_known("Al, then Alaska", &["Al".into()]), "<private>, then Alaska");
        // A long word goes everywhere, even inside another word, so a folder like LouisMeyer cannot keep it.
        assert_eq!(redact_known("LouisMeyer", &["Louis".into(), "Meyer".into()]), "LouisMeyer".replace("Louis", "<private>").replace("Meyer", "<private>"));
        assert_eq!(redact_known("SERIAL-123456 here", &["serial-123456".into()]), "<private> here");
    }

    #[test]
    fn the_apps_own_finding_text_never_has_the_shape_of_an_address_or_a_profile_path() {
        // A new evidence or rule string that looks like personal data would be changed by `redact`, which means it was
        // written to carry something it should not. Four-part driver versions are the one known exception.
        use super::super::{evaluate, parse_time, FactFile};
        let root = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("tests/fixtures/pcs");
        let mut checked = 0;
        for e in std::fs::read_dir(root).unwrap() {
            let p = e.unwrap().path();
            let name = p.file_name().unwrap().to_string_lossy().to_string();
            if !name.ends_with(".json") || name.ends_with(".expect.json") || name.ends_with(".ai.json") {
                continue;
            }
            let file: FactFile = serde_json::from_str(&std::fs::read_to_string(&p).unwrap()).unwrap();
            let exp: serde_json::Value = serde_json::from_str(&std::fs::read_to_string(p.with_extension("expect.json")).unwrap()).unwrap();
            let now = parse_time(exp["now"].as_str().unwrap()).unwrap();
            let r = evaluate(&file, now);
            let v = super::super::view::view(&file, &r, None, now, String::new());
            for f in &v.findings {
                for s in [f.title, f.line, f.why].into_iter().chain(f.evidence.iter().map(|x| x.as_str())) {
                    let version_only = s.split_whitespace().any(|w| w.matches('.').count() == 3 && w.split('.').all(|p| p.chars().all(|c| c.is_ascii_digit())));
                    if !version_only {
                        assert_eq!(redact(s), s, "{name}: {s:?} looks like personal data");
                    }
                    checked += 1;
                }
            }
        }
        assert!(checked > 20, "the check looked at something");
    }

    #[test]
    fn ordinary_text_numbers_and_long_versions_survive() {
        for keep in ["Windows build 10.0.26200.7309", "driver 31.0.101.5333", "1.2.3", "300.1.1.1", "12:34:56", "2026-12-22 10:00:00", "5 of 7 checks", "a@b", "v0.8.5"] {
            assert_eq!(redact(keep), keep);
        }
    }

    #[test]
    fn a_four_part_version_that_looks_like_an_address_is_replaced_on_purpose() {
        assert_eq!(redact("driver 1.2.3.4"), "driver <ip>");
    }

    fn view() -> ScanReportView {
        ScanReportView {
            scanned_at: "2026-12-22 10:00:00".into(),
            findings: vec![FindingView {
                id: "wifi.driver-drops".into(),
                area: "Network",
                severity: "problem",
                title: "Wi-Fi drops reported by the adapter driver",
                line: "Most disconnects came with a driver reason.",
                why: "A driver reason is a clue, not proof.",
                evidence: vec!["14 drops on network-1".into(), r"log at C:\Users\Louis\x.log from 192.168.0.9".into()],
                handling: "manual",
                state: "open",
                changes: vec![],
                restart: false,
                work: crate::scan::view::WorkView { rule: "wifi.driver-drops".into(), trigger: "", evidence_tier: "", facts: vec![] },
            }],
            opinions: vec![],
            claude: "off",
            unchecked: vec![NoteView { what: "Drive health".into(), reason: "could not be read" }],
            changes: vec![ChangeView { when: "2026-12-22 09:00:00".into(), what: "Dump type set".into() }],
            passed: 4,
            not_evaluated: 0,
            partial: false,
            wifi_drops: Some(14),
            blue_screens: None,
            outcomes: vec![],
            sent_text: "SECRET TEXT SENT TO CLAUDE for louis@example.com".into(),
            game_running: false,
        }
    }

    #[test]
    fn the_report_has_the_findings_what_was_not_checked_and_the_limits() {
        let r = support_report(&view(), "0.8.5", &[]);
        for want in ["Lathe 0.8.5", "Findings: 1", "[problem] Wi-Fi drops", "Evidence: 14 drops on network-1", "Checked and fine: 4", "Wi-Fi drops seen: 14", "Not checked (1)", "- Drive health: could not be read", "Dump type set", "not proof of a cause"] {
            assert!(r.contains(want), "missing {want:?} in:\n{r}");
        }
        assert!(!r.contains("Blue screens seen"), "a count that was not read is not shown");
    }

    #[test]
    fn hostile_names_serials_and_network_names_are_removed_when_the_caller_knows_them() {
        let mut v = view();
        v.findings[0].title = "Wi-Fi drops";
        v.findings[0].evidence = vec!["joined HOME-WIFI-Zebra4 on DESKTOP-LOUIS1".into(), "board serial SN-8842-ZX9 and user LouisMeyer".into(), "path C:\\Users\\Louis Meyer\\a".into()];
        v.unchecked.push(NoteView { what: "Disk SN-8842-ZX9".into(), reason: "could not be read" });
        let private: Vec<String> = ["home-wifi-zebra4", "Desktop-Louis1", "SN-8842-ZX9", "louismeyer", "Louis Meyer", "x"].iter().map(|s| s.to_string()).collect();
        let r = support_report(&v, "0.8.5", &private);
        for bad in ["HOME-WIFI", "Zebra4", "DESKTOP-LOUIS1", "SN-8842", "LouisMeyer", "Louis Meyer"] {
            assert!(!r.to_lowercase().contains(&bad.to_lowercase()), "leaked {bad:?} in:\n{r}");
        }
        assert!(r.contains("<private>"));
        assert!(r.contains("Wi-Fi drops"), "ordinary words stay");
    }

    #[test]
    fn short_private_words_are_ignored_so_the_text_survives() {
        assert_eq!(redact_known("a bad day", &["a".to_string(), " ".to_string()]), "a bad day");
    }

    #[test]
    fn the_report_never_holds_personal_data_or_what_was_sent_to_claude() {
        let r = support_report(&view(), "0.8.5", &[]);
        for bad in ["Louis", "192.168.0.9", "SECRET TEXT", "louis@example.com"] {
            assert!(!r.contains(bad), "leaked {bad:?} in:\n{r}");
        }
        assert!(r.contains(r"C:\Users\<user>\x.log") && r.contains("<ip>"));
    }
}
