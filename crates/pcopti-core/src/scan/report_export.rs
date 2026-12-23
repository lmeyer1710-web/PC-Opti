//! The scan report as a file the person keeps or shares: Markdown or a single self-contained HTML page.
//!
//! Every piece of text goes through the same redaction as the support report *before* it is formatted, and the
//! formatting then escapes it, so a name can neither survive nor break out into markup. The HTML has no script,
//! no link, no image and no outside resource, and says so in its own content-security policy. Nothing is uploaded:
//! the caller shows the text first and writes it only when the person saves.

use super::support::clean;
use super::view::ScanReportView;

const LEFT_OUT: &str = "Left out: network names (shown as network-N), your Windows user name, e-mail, IP and MAC addresses, the raw scan, and anything Claude wrote. A sign-in name such as DOMAIN\\user is not recognised, so read this before you share it.";

/// A finding is a reason to look, not proof.
const CAUTION: &str = "A finding is a reason to look, not proof of a cause.";

/// One report, as plain pieces, already redacted. Both formats are built from this.
struct Doc {
    title: String,
    made: String,
    findings: Vec<DocFinding>,
    checked_fine: usize,
    wifi_drops: Option<usize>,
    blue_screens: Option<usize>,
    unchecked: Vec<(String, String)>,
    changes: Vec<(String, String)>,
}

struct DocFinding {
    severity: String,
    title: String,
    line: String,
    why: String,
    evidence: Vec<String>,
    state: String,
}

fn doc(view: &ScanReportView, app_version: &str, private: &[String]) -> Doc {
    let c = |s: &str| clean(s, private);
    Doc {
        title: "Lathe scan report".into(),
        made: format!("Made by Lathe {} for the scan of {}.", c(app_version), c(&view.scanned_at)),
        findings: view
            .findings
            .iter()
            .map(|f| DocFinding { severity: c(f.severity), title: c(f.title), line: c(f.line), why: c(f.why), evidence: f.evidence.iter().map(|e| c(e)).collect(), state: c(f.state) })
            .collect(),
        checked_fine: view.passed,
        wifi_drops: view.wifi_drops,
        blue_screens: view.blue_screens,
        unchecked: view.unchecked.iter().map(|u| (c(&u.what), c(u.reason))).collect(),
        changes: view.changes.iter().map(|x| (c(&x.when), c(&x.what))).collect(),
    }
}

fn md_escape(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    for ch in s.chars() {
        match ch {
            '\\' | '`' | '*' | '_' | '[' | ']' | '<' | '>' | '|' | '!' | '#' | '(' | ')' => {
                out.push('\\');
                out.push(ch);
            }
            '\n' | '\r' => out.push(' '),
            _ => out.push(ch),
        }
    }
    // A bare address would become a clickable link in many viewers.
    out.replace("://", ":\\/\\/")
}

pub fn markdown(view: &ScanReportView, app_version: &str, private: &[String]) -> String {
    let d = doc(view, app_version, private);
    let mut t = format!("# {}\n\n{}\n\nLathe did not send this anywhere; it exists because you chose to save it.\n\n{}\n\n{}\n\n", d.title, md_escape(&d.made), md_escape(LEFT_OUT), CAUTION);
    t.push_str(&format!("## Findings ({})\n\n", d.findings.len()));
    for (i, f) in d.findings.iter().enumerate() {
        t.push_str(&format!("### {}. {} ({})\n\n{}\n\n*Why:* {}\n\n", i + 1, md_escape(&f.title), md_escape(&f.severity), md_escape(&f.line), md_escape(&f.why)));
        if !f.evidence.is_empty() {
            t.push_str("Evidence:\n\n");
            for e in &f.evidence {
                t.push_str(&format!("- {}\n", md_escape(e)));
            }
            t.push('\n');
        }
        t.push_str(&format!("State: {}\n\n", md_escape(&f.state)));
    }
    t.push_str(&format!("## Summary\n\n- Checked and fine: {}\n", d.checked_fine));
    if let Some(n) = d.wifi_drops {
        t.push_str(&format!("- Wi-Fi drops seen: {n}\n"));
    }
    if let Some(n) = d.blue_screens {
        t.push_str(&format!("- Blue screens seen: {n}\n"));
    }
    if !d.unchecked.is_empty() {
        t.push_str(&format!("\n## Not checked ({})\n\n", d.unchecked.len()));
        for (w, r) in &d.unchecked {
            t.push_str(&format!("- {}: {}\n", md_escape(w), md_escape(r)));
        }
    }
    if !d.changes.is_empty() {
        t.push_str("\n## Changes Lathe made\n\n");
        for (w, x) in &d.changes {
            t.push_str(&format!("- {}: {}\n", md_escape(w), md_escape(x)));
        }
    }
    t
}

fn esc(s: &str) -> String {
    s.chars()
        .flat_map(|c| match c {
            '&' => "&amp;".chars().collect::<Vec<_>>(),
            '<' => "&lt;".chars().collect(),
            '>' => "&gt;".chars().collect(),
            '"' => "&quot;".chars().collect(),
            '\'' => "&#39;".chars().collect(),
            c if c.is_control() => vec![' '],
            c => vec![c],
        })
        .collect()
}

pub fn html(view: &ScanReportView, app_version: &str, private: &[String]) -> String {
    let d = doc(view, app_version, private);
    let mut h = String::from("<!DOCTYPE html>\n<html lang=\"en\"><head><meta charset=\"utf-8\">\n");
    h.push_str("<meta http-equiv=\"Content-Security-Policy\" content=\"default-src 'none'; style-src 'unsafe-inline'\">\n");
    h.push_str("<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">\n<title>Lathe scan report</title>\n");
    h.push_str("<style>body{font:15px/1.5 system-ui,sans-serif;max-width:46rem;margin:2rem auto;padding:0 1rem;color:#1b1b1b}h1{font-size:1.5rem}h2{font-size:1.15rem;margin-top:2rem}article{border-left:4px solid #bbb;padding:.2rem 1rem;margin:1rem 0}article.problem{border-color:#c0392b}article.warn{border-color:#d4a017}.small{color:#555;font-size:.9rem}li{margin:.2rem 0}</style>\n</head><body>\n");
    h.push_str(&format!("<h1>{}</h1>\n<p class=\"small\">{}<br>Lathe did not send this anywhere; it exists because you chose to save it.</p>\n<p class=\"small\">{}</p>\n<p>{}</p>\n", esc(&d.title), esc(&d.made), esc(LEFT_OUT), esc(CAUTION)));
    h.push_str(&format!("<h2>Findings ({})</h2>\n", d.findings.len()));
    for (i, f) in d.findings.iter().enumerate() {
        let class = if f.severity == "problem" || f.severity == "warn" { f.severity.as_str() } else { "info" };
        h.push_str(&format!("<article class=\"{class}\"><h3>{}. {} <span class=\"small\">({})</span></h3>\n<p>{}</p>\n<p class=\"small\">Why: {}</p>\n", i + 1, esc(&f.title), esc(&f.severity), esc(&f.line), esc(&f.why)));
        if !f.evidence.is_empty() {
            h.push_str("<ul>");
            for e in &f.evidence {
                h.push_str(&format!("<li>{}</li>", esc(e)));
            }
            h.push_str("</ul>\n");
        }
        h.push_str(&format!("<p class=\"small\">State: {}</p></article>\n", esc(&f.state)));
    }
    h.push_str(&format!("<h2>Summary</h2>\n<ul><li>Checked and fine: {}</li>", d.checked_fine));
    if let Some(n) = d.wifi_drops {
        h.push_str(&format!("<li>Wi-Fi drops seen: {n}</li>"));
    }
    if let Some(n) = d.blue_screens {
        h.push_str(&format!("<li>Blue screens seen: {n}</li>"));
    }
    h.push_str("</ul>\n");
    if !d.unchecked.is_empty() {
        h.push_str(&format!("<h2>Not checked ({})</h2>\n<ul>", d.unchecked.len()));
        for (w, r) in &d.unchecked {
            h.push_str(&format!("<li>{}: {}</li>", esc(w), esc(r)));
        }
        h.push_str("</ul>\n");
    }
    if !d.changes.is_empty() {
        h.push_str("<h2>Changes Lathe made</h2>\n<ul>");
        for (w, x) in &d.changes {
            h.push_str(&format!("<li>{}: {}</li>", esc(w), esc(x)));
        }
        h.push_str("</ul>\n");
    }
    h.push_str("</body></html>\n");
    h
}

#[cfg(test)]
mod tests {
    use super::super::view::{ChangeView, FindingView, NoteView};
    use super::*;

    fn view(evidence: &str) -> ScanReportView {
        ScanReportView {
            scanned_at: "2026-12-22 10:00:00".into(),
            findings: vec![FindingView { id: "x".into(), area: "Network", severity: "problem", title: "Wi-Fi drops", line: "Most drops came with a driver reason.", why: "A clue, not proof.", evidence: vec![evidence.into()], handling: "manual", state: "open", changes: vec![], restart: false, work: crate::scan::view::WorkView { rule: "x".into(), trigger: "", evidence_tier: "", facts: vec![] } }],
            opinions: vec![],
            claude: "off",
            unchecked: vec![NoteView { what: "Drive health".into(), reason: "could not be read" }],
            changes: vec![ChangeView { when: "2026-12-22 09:00:00".into(), what: "Dump type set".into() }],
            passed: 4,
            not_evaluated: 0,
            partial: false,
            wifi_drops: Some(3),
            blue_screens: None,
            outcomes: vec![],
            sent_text: String::new(),
            game_running: false,
        }
    }

    #[test]
    fn both_formats_hold_the_findings_and_the_limits() {
        let v = view("14 drops on network-1");
        for t in [markdown(&v, "0.9.0", &[]), html(&v, "0.9.0", &[])] {
            for want in ["Wi-Fi drops", "14 drops on network-1", "not proof", "Checked and fine: 4", "Wi-Fi drops seen: 3", "Drive health", "Dump type set", "did not send this anywhere"] {
                assert!(t.contains(want), "{want} missing");
            }
        }
    }

    #[test]
    fn names_and_addresses_are_removed_in_both_formats() {
        let v = view(r"log at C:\Users\Louis\x.log from 192.168.0.9 by LOUIS-PC mac aa:bb:cc:01:02:03 mail louis@example.com");
        let private = vec!["Louis".to_string(), "LOUIS-PC".to_string()];
        for t in [markdown(&v, "0.9.0", &private), html(&v, "0.9.0", &private)] {
            for gone in ["Louis", "LOUIS", "192.168.0.9", "aa:bb:cc", "example.com"] {
                assert!(!t.to_lowercase().contains(&gone.to_lowercase()), "{gone} survived in {t}");
            }
        }
    }

    #[test]
    fn hostile_text_cannot_become_markup_or_a_link() {
        let v = view(r#"<script>alert(1)</script> <img src=x onerror=alert(1)> [click](https://evil.example/x) "quoted" & more"#);
        let h = html(&v, "0.9.0", &[]);
        assert!(!h.contains("<script") && !h.contains("<img"), "{h}");
        assert!(h.contains("&lt;script&gt;alert(1)&lt;/script&gt;"));
        assert!(!h.contains("<a ") && !h.contains("href=\"") && !h.contains("src=\"") && !h.contains("<link") && !h.contains("<iframe"), "no link or resource in the page");
        assert!(h.contains("default-src 'none'"));
        let m = markdown(&v, "0.9.0", &[]);
        let bare = m.replace("\\<", "");
        assert!(!m.contains("://") && !bare.contains("<script") && !bare.contains("<img"), "{m}");
    }

    #[test]
    fn a_report_with_nothing_found_still_reads_properly() {
        let mut v = view("x");
        v.findings.clear();
        v.unchecked.clear();
        v.changes.clear();
        let m = markdown(&v, "0.9.0", &[]);
        assert!(m.contains("Findings (0)") && m.contains("Checked and fine"));
        assert!(html(&v, "0.9.0", &[]).contains("Findings (0)"));
    }
}
