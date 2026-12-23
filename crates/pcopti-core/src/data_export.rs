//! "Export my data": the history Lathe keeps (scan snapshots, the timeline of changes) and the findings of the last
//! scan, as JSON or CSV, to a file the person picks. Everything goes through the same redaction as the support
//! report; nothing is uploaded; the caller shows the text first and writes it only when the person saves.

use crate::history::{Event, History};
use crate::scan::{redact_text, ScanReportView};
use serde_json::{json, Value};
use std::path::Path;

fn clean_value(v: &Value, private: &[String]) -> Value {
    match v {
        Value::String(s) => Value::String(redact_text(s, private)),
        Value::Array(a) => Value::Array(a.iter().map(|x| clean_value(x, private)).collect()),
        Value::Object(o) => Value::Object(o.iter().map(|(k, x)| (redact_text(k, private), clean_value(x, private))).collect()),
        other => other.clone(),
    }
}

fn document(history: &History, timeline: &[Event], view: Option<&ScanReportView>, app_version: &str) -> Value {
    let findings: Vec<Value> = view
        .map(|v| {
            v.findings
                .iter()
                .map(|f| json!({"id": f.id, "severity": f.severity, "title": f.title, "line": f.line, "why": f.why, "evidence": f.evidence, "state": f.state}))
                .collect()
        })
        .unwrap_or_default();
    json!({
        "format": "pcopti.export",
        "version": 1,
        "madeBy": format!("Lathe {app_version}"),
        "note": "Made on this PC because you asked. Lathe did not send it anywhere. Names, addresses and user names are removed; read it before you share it.",
        "lastScan": view.map(|v| v.scanned_at.clone()),
        "findings": findings,
        "snapshots": history.snapshots.iter().map(|s| json!({"takenAt": s.taken_at, "fine": s.fine, "facts": s.facts, "findings": if s.findings_saved { json!(s.findings) } else { Value::Null }})).collect::<Vec<_>>(),
        "timeline": timeline.iter().map(|e| json!({"at": e.at, "kind": e.kind, "title": e.title, "detail": e.detail, "approximate": e.approximate})).collect::<Vec<_>>(),
    })
}

/// The data as redacted, pretty JSON.
pub fn json_text(history: &History, timeline: &[Event], view: Option<&ScanReportView>, app_version: &str, private: &[String]) -> String {
    serde_json::to_string_pretty(&clean_value(&document(history, timeline, view, app_version), private)).expect("plain data serialises")
}

/// One CSV cell. A cell that a spreadsheet would run as a formula (`=`, `+`, `-`, `@`, tab, return at the start) gets a
/// leading apostrophe, and quotes, commas and line breaks are quoted.
fn cell(s: &str) -> String {
    let mut t: String = s.replace(['\r', '\n'], " ");
    if t.starts_with(['=', '+', '-', '@', '\t']) {
        t.insert(0, '\'');
    }
    if t.contains([',', '"']) {
        format!("\"{}\"", t.replace('"', "\"\""))
    } else {
        t
    }
}

/// The data as one CSV: `section,when,name,detail`. Sections: `finding`, `snapshot` (one row per remembered fact),
/// `change`. Redacted, and safe to open in a spreadsheet.
pub fn csv_text(history: &History, timeline: &[Event], view: Option<&ScanReportView>, private: &[String]) -> String {
    let c = |s: &str| cell(&redact_text(s, private));
    let mut out = String::from("section,when,name,detail\n");
    if let Some(v) = view {
        for f in &v.findings {
            out.push_str(&format!("finding,{},{},{}\n", c(&v.scanned_at), c(f.title), c(&format!("{}: {} ({})", f.severity, f.line, f.state))));
        }
    }
    for s in &history.snapshots {
        for (id, value) in &s.facts {
            out.push_str(&format!("snapshot,{},{},{}\n", c(&s.taken_at), c(id), c(&format!("{value}{}", if s.fine { " [marked fine]" } else { "" }))));
        }
    }
    for e in timeline {
        out.push_str(&format!("change,{},{},{}\n", c(&e.at), c(&e.title), c(&e.detail)));
    }
    out
}

/// Whether a path chosen in a save dialog is acceptable to write the export to. Pure text checks, so they are the
/// same everywhere: a full local path, no `..`, the right extension, not a device name, and not inside the Windows
/// or Program Files folders.
pub fn check_save_path(path: &str, format: &str, system_dirs: &[&str]) -> Result<(), String> {
    let want = match format {
        "json" => "json",
        "csv" => "csv",
        _ => return Err("Choose JSON or CSV.".into()),
    };
    let p = Path::new(path);
    let norm = path.replace('\\', "/");
    if path.starts_with("\\\\") || path.starts_with("//") {
        return Err("Pick a file on this PC, not a network address.".into());
    }
    if !(p.is_absolute() || norm.chars().nth(1) == Some(':') && norm.chars().nth(2) == Some('/')) {
        return Err("Pick a full file path.".into());
    }
    if norm.split('/').any(|s| s == ".." || s == ".") {
        return Err("That path is not allowed.".into());
    }
    let name = norm.rsplit('/').next().unwrap_or("");
    let (stem, ext) = name.rsplit_once('.').unwrap_or((name, ""));
    if stem.is_empty() || !ext.eq_ignore_ascii_case(want) {
        return Err(format!("The file name must end in .{want}."));
    }
    let up = stem.to_ascii_uppercase();
    let base = up.split('.').next().unwrap_or("");
    if ["CON", "PRN", "AUX", "NUL"].contains(&base) || (base.len() == 4 && (base.starts_with("COM") || base.starts_with("LPT")) && base.as_bytes()[3].is_ascii_digit()) {
        return Err("That is not a usable file name.".into());
    }
    let lower = norm.to_lowercase();
    for d in system_dirs.iter().filter(|d| !d.trim().is_empty()) {
        let d = d.replace('\\', "/").trim_end_matches('/').to_lowercase();
        if lower == d || lower.starts_with(&format!("{d}/")) {
            return Err("Pick a folder of your own, such as Documents or Downloads, not a system folder.".into());
        }
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::history::{Kind, Snapshot};
    use crate::scan::{ChangeView, FindingView, NoteView};
    use std::collections::BTreeMap;

    fn data() -> (History, Vec<Event>, ScanReportView) {
        let mut facts = BTreeMap::new();
        facts.insert("sys.windows.build".to_string(), "26200.7309".to_string());
        facts.insert("sys.gpu.name#gpu-1".to_string(), "=cmd|' /c calc'!A1".to_string());
        let h = History { snapshots: vec![Snapshot { taken_at: "2026-12-22 10:00:00".into(), facts, fine: true, findings: BTreeMap::new(), findings_saved: false }] };
        let t = vec![Event { at: "2026-12-22 10:00:00".into(), kind: Kind::Windows, title: "Windows build".into(), detail: r#"from 1, to 2 at C:\Users\Louis\x, ip 10.1.2.3, "quoted", more"#.into(), tweak_id: None, approximate: true }];
        let v = ScanReportView {
            scanned_at: "2026-12-22 10:05:00".into(),
            findings: vec![FindingView { id: "x".into(), area: "Network", severity: "warn", title: "Wi-Fi, drops", line: "Some line", why: "w", evidence: vec!["LOUIS-PC".into()], handling: "manual", state: "open", changes: vec![], restart: false, work: crate::scan::WorkView { rule: "x".into(), trigger: "", evidence_tier: "", facts: vec![] } }],
            opinions: vec![],
            claude: "off",
            unchecked: vec![NoteView { what: "a".into(), reason: "b" }],
            changes: vec![ChangeView { when: "w".into(), what: "x".into() }],
            passed: 1,
            not_evaluated: 0,
            wifi_drops: None,
            blue_screens: None,
            outcomes: vec![],
            sent_text: String::new(),
            game_running: false,
            partial: false,
        };
        (h, t, v)
    }

    #[test]
    fn json_has_every_section_and_no_personal_data() {
        let (h, t, v) = data();
        let private = vec!["Louis".to_string(), "LOUIS-PC".to_string()];
        let text = json_text(&h, &t, Some(&v), "0.9.0", &private);
        let doc: Value = serde_json::from_str(&text).unwrap();
        assert_eq!(doc["format"], "pcopti.export");
        assert_eq!(doc["snapshots"][0]["fine"], true);
        assert_eq!(doc["timeline"][0]["title"], "Windows build");
        assert_eq!(doc["findings"][0]["title"], "Wi-Fi, drops");
        for gone in ["Louis", "LOUIS-PC", "10.1.2.3"] {
            assert!(!text.to_lowercase().contains(&gone.to_lowercase()), "{gone} survived");
        }
    }

    #[test]
    fn csv_quotes_commas_and_defuses_formulas_and_redacts() {
        let (h, t, v) = data();
        let text = csv_text(&h, &t, Some(&v), &["Louis".to_string(), "LOUIS-PC".to_string()]);
        assert!(text.starts_with("section,when,name,detail\n"));
        assert!(text.contains("\"Wi-Fi, drops\""), "{text}");
        assert!(text.contains("'=cmd|"), "a formula-looking cell gets an apostrophe: {text}");
        assert!(!text.lines().any(|l| l.split(',').any(|c| c.starts_with("=cmd"))), "no cell starts as a formula");
        for gone in ["Louis", "LOUIS-PC", "10.1.2.3"] {
            assert!(!text.to_lowercase().contains(&gone.to_lowercase()), "{gone} survived in {text}");
        }
        assert_eq!(text.lines().count(), 1 + 1 + 2 + 1, "header, one finding, two facts, one change");
    }

    #[test]
    fn with_no_scan_and_no_history_the_export_is_still_valid() {
        let h = History::default();
        let j: Value = serde_json::from_str(&json_text(&h, &[], None, "0.9.0", &[])).unwrap();
        assert!(j["findings"].as_array().unwrap().is_empty() && j["lastScan"].is_null());
        assert_eq!(csv_text(&h, &[], None, &[]), "section,when,name,detail\n");
    }

    #[test]
    fn the_chosen_path_must_be_a_safe_place_with_the_right_ending() {
        let sys = ["C:\\Windows", "C:\\Program Files", "C:\\Program Files (x86)", "C:\\ProgramData"];
        for ok in [r"C:\Users\x\Documents\lathe.json", r"D:\backup\lathe.JSON"] {
            assert!(check_save_path(ok, "json", &sys).is_ok(), "{ok}");
        }
        assert!(check_save_path(r"C:\Users\x\lathe.csv", "csv", &sys).is_ok());
        for (bad, fmt) in [
            (r"C:\Users\x\lathe.csv", "json"),
            (r"C:\Users\x\lathe", "json"),
            (r"C:\Users\x\.json", "json"),
            (r"C:\Users\x\..\..\Windows\lathe.json", "json"),
            (r"\\server\share\lathe.json", "json"),
            (r"lathe.json", "json"),
            (r"C:\Users\x\CON.json", "json"),
            (r"C:\Users\x\com1.json", "json"),
            (r"C:\Windows\System32\lathe.json", "json"),
            (r"c:\program files\x\lathe.json", "json"),
            (r"C:\Users\x\lathe.json", "xml"),
        ] {
            assert!(check_save_path(bad, fmt, &sys).is_err(), "{bad}");
        }
    }
}
