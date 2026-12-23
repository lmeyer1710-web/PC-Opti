//! Runs the rules on one scan file and returns the text the `scan_fixture` example prints. Reads one file, changes nothing.
use super::{evaluate, finding_title, fmt_time, parse_time, severity_of, Fact, FactFile};
use std::path::Path;

/// `now_arg` is a time such as 2026-12-22T10:00:00Z; without it the time comes from a sibling `<name>.expect.json`, else the clock.
/// Like the fixture tests, facts that do not say whether the PC is managed by an organisation are filled in as "no" (a PC at
/// home), and facts without `readAt` get the scan time. `Err` is a message for a bad argument or an unreadable file.
pub fn fixture_report(path: &str, now_arg: Option<&str>, json: bool) -> Result<String, String> {
    let text = std::fs::read_to_string(path).map_err(|e| format!("cannot read {path}: {e}"))?;
    let mut file: FactFile = serde_json::from_str(&text).map_err(|e| format!("{path} is not a scan file: {e}"))?;
    let from_expect = std::fs::read_to_string(Path::new(path).with_extension("expect.json")).ok().and_then(|t| serde_json::from_str::<serde_json::Value>(&t).ok()).and_then(|v| v["now"].as_str().map(str::to_string));
    let now_text = now_arg.map(str::to_string).or(from_expect);
    let now = match &now_text {
        Some(t) => parse_time(t).ok_or_else(|| format!("cannot read the time {t}"))?,
        None => std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map(|d| d.as_secs() as i64).unwrap_or(0),
    };
    let stamp = now_text.unwrap_or_else(|| fmt_time(now));
    for (id, v) in [("sys.domain_joined", serde_json::json!(false)), ("sys.mdm_enrollments", serde_json::json!(0))] {
        if !file.facts.iter().any(|f| f.id == id) {
            file.facts.push(serde_json::from_value::<Fact>(serde_json::json!({"id": id, "value": v, "state": "ok", "readAt": stamp})).map_err(|e| e.to_string())?);
        }
    }
    for f in file.facts.iter_mut() {
        if f.read_at.is_none() {
            f.read_at = Some(stamp.clone());
        }
    }
    let r = evaluate(&file, now);
    if json {
        return serde_json::to_string_pretty(&r).map_err(|e| e.to_string());
    }
    let mut out = format!("{path}, judged at {stamp}\n");
    if r.findings.is_empty() {
        out += "No findings.\n";
    }
    for f in &r.findings {
        out += &format!("- {} [{}] {}\n    evidence: {}\n", f.rule, severity_of(f.rule).unwrap_or("?"), finding_title(f.rule), f.evidence.join(", "));
    }
    out += &format!("Automatic fixes allowed: {}\n", if r.automatic_fixes.is_empty() { "none".into() } else { r.automatic_fixes.join(", ") });
    out += &format!("Not checked: {}\n", if r.not_checked.is_empty() { "nothing".into() } else { r.not_checked.join(", ") });
    Ok(out)
}
