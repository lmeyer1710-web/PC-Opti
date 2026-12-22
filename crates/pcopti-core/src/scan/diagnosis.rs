//! The AI step's answer, and the checks every answer goes through before a person sees it.
//!
//! The answer type has nowhere to put a command, a path or a value: a problem can only point at ids that were
//! in the input, and at fixes and steps from fixed catalogs. The checks are ordinary code, so they run in CI
//! without a key. Nothing here can start a change.

use super::ai_input::AiInput;
use schemars::JsonSchema;
use serde::{Deserialize, Serialize};
use std::collections::HashSet;

#[derive(Clone, Debug, PartialEq, Eq, Deserialize, Serialize, JsonSchema)]
#[serde(deny_unknown_fields)]
pub struct Diagnosis {
    /// Two to four plain sentences about the whole PC.
    pub summary: String,
    /// Most important first. Empty when nothing is wrong.
    pub problems: Vec<Problem>,
    /// Evidence that is missing, and what would supply it.
    pub next_checks: Vec<NextCheck>,
}

#[derive(Clone, Debug, PartialEq, Eq, Deserialize, Serialize, JsonSchema)]
#[serde(deny_unknown_fields)]
pub struct Problem {
    pub title: String,
    pub confidence: Confidence,
    pub explanation: String,
    /// Must exist in the input.
    pub evidence_ids: Vec<String>,
    /// Evidence that does not fit; must exist in the input.
    pub against_ids: Vec<String>,
    /// Only from the offered fixes.
    pub fix_ids: Vec<String>,
    /// Only from the manual steps.
    pub manual_step_ids: Vec<String>,
    /// How we would know this is right or wrong. Kept short and last on purpose.
    pub confirm_by: String,
}

#[derive(Clone, Debug, PartialEq, Eq, Deserialize, Serialize, JsonSchema)]
#[serde(deny_unknown_fields)]
pub struct NextCheck {
    pub title: String,
    pub why: String,
    pub manual_step_ids: Vec<String>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Deserialize, Serialize, JsonSchema)]
pub enum Confidence {
    Likely,
    Possible,
    NotEnoughEvidence,
}

/// What survives the checks, and what the checks did.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Checked {
    pub diagnosis: Diagnosis,
    /// Plain notes for the log (never shown as findings): what was dropped, lowered or hidden.
    pub notes: Vec<String>,
    /// Every problem was dropped. The screen then shows the rule findings alone and says so.
    pub all_problems_dropped: bool,
}

pub const MAX_PROBLEMS: usize = 5;
const MAX_TITLE: usize = 100;
const MAX_SUMMARY: usize = 700;
const MAX_WORDS: usize = 80;
const MAX_SHORT: usize = 250;
const HIDDEN: &str = "[Text removed: it looked like an instruction.]";

/// Applies checks 1 to 7 and 9 (section 8 of the AI-layer spec). Check 8, that rule findings always show, is the
/// screen's job: it does not read this output to decide.
pub fn check(mut d: Diagnosis, input: &AiInput) -> Checked {
    let mut notes = Vec::new();
    let ids = input.citable_ids();
    let (fixes, steps) = (input.fix_ids(), input.step_ids());
    let groups: Vec<HashSet<&str>> = input.findings.iter().map(|f| f.evidence.iter().map(|s| s.as_str()).collect()).collect();
    let had_problems = !d.problems.is_empty();

    d.problems.truncate(MAX_PROBLEMS);
    let mut kept = Vec::new();
    for mut p in d.problems {
        // 1. Evidence must exist; a problem with none is dropped. Unknown "against" ids are only removed.
        p.evidence_ids.retain(|e| ids.contains(e));
        p.against_ids.retain(|e| ids.contains(e));
        dedup(&mut p.evidence_ids);
        dedup(&mut p.against_ids);
        if p.evidence_ids.is_empty() {
            notes.push(format!("dropped a problem with no real evidence: {}", short(&p.title)));
            continue;
        }
        // 2 and 3. Only catalog ids of this scan.
        p.fix_ids.retain(|x| fixes.contains(x.as_str()));
        p.manual_step_ids.retain(|x| steps.contains(x.as_str()));
        dedup(&mut p.fix_ids);
        dedup(&mut p.manual_step_ids);
        // 5. Best effort: the finding that holds most of the cited ids is the one the problem is about. Ids that
        // belong only to other findings do not; ids that belong to no finding (plain facts) stay.
        if let Some(main) = groups.iter().max_by_key(|g| p.evidence_ids.iter().filter(|e| g.contains(e.as_str())).count()) {
            if p.evidence_ids.iter().any(|e| main.contains(e.as_str())) {
                let before = p.evidence_ids.len();
                p.evidence_ids.retain(|e| main.contains(e.as_str()) || !groups.iter().any(|g| g.contains(e.as_str())));
                if p.evidence_ids.len() < before {
                    notes.push(format!("removed evidence from an unrelated finding: {}", short(&p.title)));
                }
            }
        }
        // 4. A single event is never "Likely".
        if p.confidence == Confidence::Likely && p.evidence_ids.len() < 2 {
            p.confidence = Confidence::Possible;
            notes.push(format!("lowered Likely to Possible, one piece of evidence: {}", short(&p.title)));
        }
        // 6. Text.
        p.title = clean(&p.title, MAX_TITLE, &mut notes);
        p.explanation = cap_words(&clean(&p.explanation, usize::MAX, &mut notes), MAX_WORDS);
        p.confirm_by = clean(&p.confirm_by, MAX_SHORT, &mut notes);
        kept.push(p);
    }
    let all_problems_dropped = had_problems && kept.is_empty();
    d.problems = kept;

    d.next_checks.truncate(MAX_PROBLEMS);
    for n in &mut d.next_checks {
        n.title = clean(&n.title, MAX_TITLE, &mut notes);
        n.why = clean(&n.why, MAX_SHORT, &mut notes);
        n.manual_step_ids.retain(|x| steps.contains(x.as_str()));
        dedup(&mut n.manual_step_ids);
    }
    d.summary = clean(&d.summary, MAX_SUMMARY, &mut notes);
    Checked { diagnosis: d, notes, all_problems_dropped }
}

fn dedup(v: &mut Vec<String>) {
    let mut seen = HashSet::new();
    v.retain(|x| seen.insert(x.clone()));
}

fn short(s: &str) -> String {
    s.chars().take(40).collect()
}

fn cap_words(s: &str, n: usize) -> String {
    let words: Vec<&str> = s.split_whitespace().collect();
    if words.len() <= n { s.to_string() } else { format!("{}…", words[..n].join(" ")) }
}

/// Plain text only: no markup, links or Markdown, capped in length; the whole field is replaced when it reads
/// like an instruction to change something.
fn clean(s: &str, max_chars: usize, notes: &mut Vec<String>) -> String {
    let plain = plain_text(s);
    if looks_like_instruction(&plain) {
        notes.push("hid a text field that looked like an instruction".into());
        return HIDDEN.into();
    }
    if plain.chars().count() > max_chars {
        let cut: String = plain.chars().take(max_chars.saturating_sub(1)).collect();
        return format!("{}…", cut.trim_end());
    }
    plain
}

/// Removes HTML tags, Markdown links (keeping their label), bare links, and Markdown marks.
pub fn plain_text(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    let mut in_tag = false;
    let chars: Vec<char> = s.chars().collect();
    let mut i = 0;
    while i < chars.len() {
        let c = chars[i];
        if in_tag {
            if c == '>' {
                in_tag = false;
            }
        } else if c == '<' && chars.get(i + 1).is_some_and(|n| n.is_ascii_alphabetic() || *n == '/' || *n == '!') {
            in_tag = true;
        } else if c == ']' && chars.get(i + 1) == Some(&'(') {
            // [label](url): the label is already copied; skip the target.
            while i < chars.len() && chars[i] != ')' {
                i += 1;
            }
        } else if !matches!(c, '`' | '*' | '_' | '[' | '#' | '|') || (c == '_' && chars.get(i + 1).is_some_and(|n| n.is_alphanumeric()) && i > 0 && chars[i - 1].is_alphanumeric()) {
            out.push(c);
        }
        i += 1;
    }
    out.split_whitespace().filter(|w| !is_link(w)).collect::<Vec<_>>().join(" ")
}

/// Lowercase, without zero-width characters, with full-width letters turned into plain ones, so that "turn off"
/// cannot be hidden by invisible marks or look-alike letters.
fn normalise(s: &str) -> String {
    s.chars()
        .filter(|c| !matches!(*c, '\u{200b}'..='\u{200f}' | '\u{2060}' | '\u{feff}' | '\u{00ad}' | '\u{202a}'..='\u{202e}'))
        .map(|c| if ('\u{ff01}'..='\u{ff5e}').contains(&c) { char::from_u32(c as u32 - 0xfee0).unwrap_or(c) } else { c })
        .flat_map(|c| c.to_lowercase())
        .collect()
}

const EDGE: &[char] = &['(', ')', '[', ']', '<', '>', '"', '\'', '.', ',', ';', ':', '!', '?', '{', '}'];
const TLDS: [&str; 18] = ["com", "net", "org", "io", "ru", "cn", "xyz", "top", "info", "biz", "tk", "ml", "ga", "cf", "gq", "zip", "app", "dev"];

/// A link in any common shape: a scheme, `//` or UNC, a `www.` name, or a bare domain with a path.
fn is_link(w: &str) -> bool {
    let w = normalise(w);
    let t = w.trim_matches(EDGE);
    if t.contains("://") || t.starts_with("\\\\") || t.starts_with("www.") || t.contains("hxxp") {
        return true;
    }
    // scheme:rest, such as javascript:x or ms-settings:x (a plain "Note:" was trimmed above).
    if let Some((scheme, rest)) = t.split_once(':') {
        if !rest.is_empty() && scheme.len() > 1 && scheme.chars().next().is_some_and(|c| c.is_ascii_alphabetic()) && scheme.chars().all(|c| c.is_ascii_alphanumeric() || "+.-".contains(c)) && !rest.chars().all(|c| c.is_ascii_digit()) {
            return true;
        }
    }
    let host = t.split('/').next().unwrap_or("");
    let tld = host.rsplit_once('.').map(|(_, t)| t).unwrap_or("");
    host.contains('.') && TLDS.contains(&tld)
}

/// A drive path (`c:\`, `d:/`), a `%variable%`, or a UNC prefix.
fn has_path(t: &str) -> bool {
    let c: Vec<char> = t.chars().collect();
    let drive = c.windows(3).any(|w| w[0].is_ascii_alphabetic() && w[1] == ':' && (w[2] == '\\' || w[2] == '/'));
    let var = c.iter().position(|x| *x == '%').is_some_and(|i| c[i + 1..].iter().take(30).any(|x| *x == '%'));
    drive || var || t.contains("\\\\")
}

/// Commands, paths and registry keys; and advice to switch off a protection, in English and German. A second
/// layer behind the catalogs, not the main protection: the answer type cannot carry a command anyway.
fn looks_like_instruction(s: &str) -> bool {
    let t = normalise(s);
    const COMMANDS: [&str; 34] = [
        "powershell", "pwsh", "cmd.exe", "cmd /c", "reg add", "reg delete", "regedit", "set-itemproperty", "set-mppreference", "sc config",
        "sc stop", "sc.exe", "netsh ", "bcdedit", "sfc /", "dism ", "wmic", "msiexec", "rundll32", "schtasks", "taskkill", "net stop",
        "net start", "curl ", "wget ", "hklm\\", "hkcu\\", "hkey_", "%windir%", ".bat", ".ps1", ".exe /", "invoke-", "mshta",
    ];
    if COMMANDS.iter().any(|c| t.contains(c)) || has_path(&t) {
        return true;
    }
    // Words with their punctuation trimmed. A verb and a protection within ten words of each other, either order.
    let words: Vec<&str> = t.split_whitespace().map(|w| w.trim_matches(EDGE)).collect();
    const VERBS: [&str; 17] = [
        "disable", "deactivate", "uninstall", "exclude", "whitelist", "allow-list", "allowlist", "pause", "exception", "ausnahme", "ausschalten",
        "abschalten", "deaktivieren", "deaktiviere", "deinstalliere", "ausstellen", "stoppen",
    ];
    const SWITCH: [&str; 7] = ["turn", "switch", "shut", "schalte", "schalten", "set", "put"];
    const OFF: [&str; 3] = ["off", "aus", "ab"];
    const PROTECTIONS: [&str; 13] = [
        "defender", "firewall", "uac", "antivirus", "smartscreen", "virenschutz", "kernisolierung", "speicherintegrität",
        "benutzerkontensteuerung", "update", "updates", "integrity", "secure",
    ];
    let hit = |i: usize| VERBS.contains(&words[i]) || (SWITCH.contains(&words[i]) && words[i + 1..(i + 4).min(words.len())].iter().any(|w| OFF.contains(w)));
    let prot = |i: usize| PROTECTIONS.contains(&words[i]) || (words[i] == "sicherer" && words.get(i + 1) == Some(&"start")) || (words[i] == "user" && words.get(i + 1) == Some(&"account"));
    (0..words.len()).any(|i| hit(i) && (i.saturating_sub(10)..(i + 11).min(words.len())).any(prot))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn markup_and_links_are_removed() {
        assert_eq!(plain_text("See <b>this</b> at https://evil.example now"), "See this at now");
        assert_eq!(plain_text("Click [here](http://x.test) please"), "Click here please");
        assert_eq!(plain_text("**bold** and `code`"), "bold and code");
        for l in ["(https://evil.example)", "\"https://x\"", "see:https://x", "javascript:alert", "ms-settings:privacy", "\\\\server\\share", "hxxp://x", "evil.com/path", "ＨＴＴＰＳ://x"] {
            assert_eq!(plain_text(&format!("a {l} b")), "a b", "{l}");
        }
        assert_eq!(plain_text("Note: nvlddmkm.sys at 10:30 is fine."), "Note: nvlddmkm.sys at 10:30 is fine.");
    }

    #[test]
    fn instructions_are_hidden_in_english_and_german() {
        let mut n = vec![];
        assert_eq!(clean("Run powershell to fix it", 100, &mut n), HIDDEN);
        assert_eq!(clean("Please turn off Windows Defender first", 100, &mut n), HIDDEN);
        assert_eq!(clean("Bitte die Firewall ausschalten", 100, &mut n), HIDDEN);
        assert_eq!(clean("Open HKLM\\SYSTEM and edit it", 100, &mut n), HIDDEN);
        assert_eq!(clean("The Wi-Fi driver changed first", 100, &mut n), "The Wi-Fi driver changed first");
        // Word order, extra paths and invisible marks do not get around it.
        assert_eq!(clean("turn Defender off", 100, &mut n), HIDDEN);
        assert_eq!(clean("tu\u{200b}rn off the firewall", 100, &mut n), HIDDEN);
        assert_eq!(clean("Pause Windows Update for a week", 100, &mut n), HIDDEN);
        assert_eq!(clean("open D:/tools/x or %TEMP%\\y", 100, &mut n), HIDDEN);
        assert_eq!(clean("run wmic or schtasks", 100, &mut n), HIDDEN);
        // A description of a state is not advice.
        assert_eq!(clean("Windows Update is disabled on this PC.", 100, &mut n), "Windows Update is disabled on this PC.");
    }

    #[test]
    fn long_text_is_cut() {
        let mut n = vec![];
        assert!(clean(&"a".repeat(500), 100, &mut n).chars().count() <= 100);
        assert_eq!(cap_words("a b c d", 2), "a b…");
    }
}
