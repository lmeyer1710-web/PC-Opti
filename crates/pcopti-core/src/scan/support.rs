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

/// Replaces what looks like personal data. Recognised: the user-name part of a profile path (`C:\Users\<name>\`;
/// the name may hold spaces, so it runs to the next separator, quote or line end and can swallow a word that follows),
/// email addresses, IPv4 addresses (every part 0 to 255), and MAC addresses (six hex pairs). A version number
/// whose four parts all happen to be 255 or lower, such as `1.2.3.4`, is also replaced: losing a version is
/// better than leaking an address.
pub fn redact(text: &str) -> String {
    let text = redact_profile_paths(text);
    text.split_inclusive(|c: char| c.is_whitespace()).map(redact_token).collect()
}

fn redact_profile_paths(text: &str) -> String {
    let mut out = String::with_capacity(text.len());
    let mut rest = text;
    loop {
        // Find the next "\Users\" or "/Users/", ignoring case.
        let lower = rest.to_ascii_lowercase();
        let hit = ["\\users\\", "/users/"].iter().filter_map(|p| lower.find(p).map(|i| (i, p.len()))).min();
        let Some((i, plen)) = hit else { break };
        let after = i + plen;
        out.push_str(&rest[..after]);
        let tail = &rest[after..];
        let end = tail.find(|c: char| matches!(c, '\\' | '/' | '\n' | '\r' | '"' | '\'' | ',' | ';')).unwrap_or(tail.len());
        // Public, Default and All Users are not a person's name.
        let name = &tail[..end];
        let keep = ["public", "default", "default user", "all users"].contains(&name.to_ascii_lowercase().as_str());
        out.push_str(if keep || name.is_empty() { name } else { "<user>" });
        rest = &tail[end..];
    }
    out.push_str(rest);
    out
}

fn redact_token(token: &str) -> String {
    let core = token.trim_matches(|c: char| c.is_whitespace() || matches!(c, ',' | ';' | '(' | ')' | '[' | ']' | '"' | '\'' | '<' | '>' | '.'));
    if core.is_empty() {
        return token.to_string();
    }
    let replacement = if is_email(core) {
        Some("<email>")
    } else if is_ipv4(core) {
        Some("<ip>")
    } else if is_mac(core) {
        Some("<mac>")
    } else {
        None
    };
    match replacement {
        Some(r) => token.replacen(core, r, 1),
        None => token.to_string(),
    }
}

fn is_email(s: &str) -> bool {
    let Some((local, domain)) = s.split_once('@') else { return false };
    !local.is_empty() && domain.contains('.') && !domain.starts_with('.') && !domain.ends_with('.') && !domain.contains('@')
}

fn is_ipv4(s: &str) -> bool {
    let parts: Vec<&str> = s.split('.').collect();
    parts.len() == 4 && parts.iter().all(|p| !p.is_empty() && p.len() <= 3 && p.bytes().all(|b| b.is_ascii_digit()) && p.parse::<u16>().is_ok_and(|n| n <= 255))
}

fn is_mac(s: &str) -> bool {
    for sep in [':', '-'] {
        let parts: Vec<&str> = s.split(sep).collect();
        if parts.len() == 6 && parts.iter().all(|p| p.len() == 2 && p.bytes().all(|b| b.is_ascii_hexdigit())) {
            return true;
        }
    }
    false
}

/// Replaces each of `private` (a user name, the computer name, a serial number, a network name the caller knows)
/// wherever it appears, ignoring case. Words shorter than 3 characters are skipped: replacing "a" would wreck
/// the text and hide nothing.
fn redact_known(text: &str, private: &[String]) -> String {
    let mut out = text.to_string();
    for word in private.iter().map(|w| w.trim()).filter(|w| w.chars().count() >= 3) {
        let lower_word = word.to_lowercase();
        let mut result = String::with_capacity(out.len());
        let mut rest = out.as_str();
        loop {
            let lower = rest.to_lowercase();
            // Lowercasing can change byte lengths for some letters; only trust a hit when both strings are the same length.
            if lower.len() != rest.len() {
                result.push_str(rest);
                break;
            }
            match lower.find(&lower_word) {
                Some(i) => {
                    result.push_str(&rest[..i]);
                    result.push_str("<private>");
                    rest = &rest[i + word.len()..];
                }
                None => {
                    result.push_str(rest);
                    break;
                }
            }
        }
        out = result;
    }
    out
}

/// The report as plain text, already redacted. `private` is what the caller knows to be personal on this PC
/// (Windows user name, computer name, and so on); each is removed wherever it appears, on top of the pattern checks.
pub fn support_report(view: &ScanReportView, app_version: &str, private: &[String]) -> String {
    let mut t = String::new();
    t.push_str(&format!("Lathe support report\nMade by Lathe {app_version} for the scan of {}.\n", view.scanned_at));
    t.push_str("Lathe did not send this anywhere; it exists because you chose to copy or save it.\n");
    t.push_str("Left out: network names (shown as network-N), your Windows user name, e-mail, IP and MAC addresses, the raw scan, and anything Claude wrote.\n");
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
            }],
            opinions: vec![],
            claude: "off",
            unchecked: vec![NoteView { what: "Drive health".into(), reason: "could not be read" }],
            changes: vec![ChangeView { when: "2026-12-22 09:00:00".into(), what: "Dump type set".into() }],
            passed: 4,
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
