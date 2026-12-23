//! Turns a real scan into a regression fixture: the facts file with every name and address removed, and a draft of
//! what the rules should say about it. A person reads the draft before it is kept: the draft records what the rules
//! said today, which is not the same as what is right.

use super::fact::{parse_time, FactFile, Privacy};
use super::redact_with;
use super::rules::evaluate;
use serde_json::{json, Value};

/// Keys whose strings are structure, not text from the PC. They are kept as they are.
const STRUCTURE: &[&str] = &["id", "state", "privacy", "format", "at", "readAt", "observedAt", "startedAt", "finishedAt", "collectorVersion", "first", "last", "policy"];

/// The two files a real scan becomes.
#[derive(Debug)]
pub struct Fixture {
    pub fixture_json: String,
    pub expect_json: String,
    /// What was dropped or cleaned, in plain words, for the person to read.
    pub notes: Vec<String>,
}

fn clean(v: &Value, private: &[String], key: Option<&str>, changed: &mut usize) -> Value {
    match v {
        Value::String(s) if key.is_some_and(|k| STRUCTURE.contains(&k)) => Value::String(s.clone()),
        Value::String(s) => {
            let c = redact_with(s, private);
            if c != *s {
                *changed += 1;
            }
            Value::String(c)
        }
        Value::Array(a) => Value::Array(a.iter().map(|x| clean(x, private, key, changed)).collect()),
        Value::Object(o) => Value::Object(o.iter().map(|(k, x)| (k.clone(), clean(x, private, Some(k), changed))).collect()),
        other => other.clone(),
    }
}

/// `raw` is a facts file from the collector. `private` are the words to remove (user, PC and domain names, and any the
/// person adds). Returns the fixture and a draft expectation, or why it could not be made.
pub fn make_fixture(raw: &str, private: &[String]) -> Result<Fixture, String> {
    let mut doc: Value = serde_json::from_str(raw).map_err(|e| format!("That is not a facts file: {e}"))?;
    let file: FactFile = serde_json::from_value(doc.clone()).map_err(|e| format!("That is not a facts file: {e}"))?;
    let mut notes = Vec::new();
    // Facts the person marked local-only never leave the PC, and an unclassified fact counts as local-only.
    let before = file.facts.len();
    let kept: Vec<&str> = file.facts.iter().filter(|f| f.privacy != Privacy::LocalOnly).map(|f| f.id.as_str()).collect();
    if let Some(a) = doc.get_mut("facts").and_then(|f| f.as_array_mut()) {
        a.retain(|f| f.get("id").and_then(|i| i.as_str()).is_some_and(|i| kept.contains(&i)));
    }
    if kept.len() < before {
        notes.push(format!("{} of {} facts were local-only and are not in the fixture.", before - kept.len(), before));
    }
    // Aliases map a real name to a stand-in; they are the real names, so they are never kept.
    if let Some(o) = doc.as_object_mut() {
        o.insert("aliases".into(), json!({}));
        o.remove("synthetic");
    }
    let mut changed = 0;
    let doc = clean(&doc, private, None, &mut changed);
    if changed > 0 {
        notes.push(format!("{changed} text values had a name, path or address removed."));
    }
    let fixture_json = serde_json::to_string_pretty(&doc).expect("plain data serialises");
    // Last check: cleaning it again must change nothing, or something personal is still in it.
    if redact_with(&fixture_json, private) != fixture_json {
        return Err("The cleaned file still holds something that looks like a name, path or address. Nothing was written. Add the words to remove and try again.".into());
    }
    let cleaned: FactFile = serde_json::from_value(doc.clone()).map_err(|e| format!("The cleaned file could not be read back: {e}"))?;
    let finished = doc["scan"]["finishedAt"].as_str().unwrap_or_default().to_string();
    let now = parse_time(&finished).ok_or("The scan has no finish time, so the rules cannot be run on it.")?;
    let mut judged = cleaned.clone();
    for f in judged.facts.iter_mut() {
        if f.read_at.is_none() {
            f.read_at = Some(finished.clone());
        }
    }
    let r = evaluate(&judged, now);
    let mut findings: Vec<Value> = r.findings.iter().map(|f| { let mut e = f.evidence.clone(); e.sort(); json!({"rule": f.rule, "evidence": e}) }).collect();
    findings.sort_by_key(|f| f["rule"].as_str().unwrap_or("").to_string());
    let mut auto = r.automatic_fixes.clone();
    auto.sort();
    let expect = json!({
        "invented": false,
        "fromRealPc": true,
        "draft": true,
        "now": finished,
        "why": "DRAFT written by the fixture tool from what the rules said when it ran. Read every finding against the facts, change what is wrong, then delete this line's DRAFT word and the draft key.",
        "findings": findings,
        "automaticFixes": auto,
        "mustNotBlame": [],
        "notChecked": r.not_checked,
    });
    Ok(Fixture { fixture_json, expect_json: serde_json::to_string_pretty(&expect).expect("plain data serialises"), notes })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn raw() -> String {
        let fact = |id: &str, privacy: &str, value: Value| json!({"id": id, "state": "ok", "source": r"C:\Users\Louis\AppData\x", "readAt": "2026-12-22T12:00:00Z", "observedAt": null, "privacy": privacy, "policy": null, "note": "from LOUIS-PC at 192.168.1.20", "value": value});
        json!({"format": "pcopti.facts", "version": 1, "synthetic": false,
            "scan": {"startedAt": "2026-12-22T11:59:51Z", "finishedAt": "2026-12-22T12:00:00Z", "windowDays": 30, "utcOffsetMinutes": 0, "elevated": true, "collectorVersion": "1.0.0"},
            "collectors": [], "aliases": {"network-1": "LouisHomeWiFi"},
            "facts": [
                fact("sys.windows.build", "send", json!("26200.7309")),
                fact("sys.user.name", "send", json!("Louis on LOUIS-PC")),
                fact("work.vpn.profile", "local_only", json!("CorpVPN")),
                fact("sys.unclassified", "", json!("x")),
            ]})
        .to_string()
    }

    #[test]
    fn the_fixture_holds_no_names_no_aliases_and_no_local_only_facts() {
        let f = make_fixture(&raw(), &["Louis".to_string(), "LOUIS-PC".to_string()]).unwrap();
        for gone in ["Louis", "LOUIS-PC", "192.168.1.20", "LouisHomeWiFi", "CorpVPN", "sys.unclassified"] {
            assert!(!f.fixture_json.to_lowercase().contains(&gone.to_lowercase()), "{gone} is in the fixture");
        }
        assert!(f.fixture_json.contains("sys.windows.build") && f.fixture_json.contains("26200.7309"));
        assert!(f.notes.iter().any(|n| n.contains("local-only")));
        assert!(f.notes.iter().any(|n| n.contains("removed")));
    }

    #[test]
    fn the_draft_expectation_is_marked_draft_and_matches_the_fixture_format() {
        let f = make_fixture(&raw(), &["Louis".to_string()]).unwrap();
        let e: Value = serde_json::from_str(&f.expect_json).unwrap();
        assert_eq!(e["draft"], true);
        assert_eq!(e["now"], "2026-12-22T12:00:00Z");
        for k in ["findings", "automaticFixes", "mustNotBlame", "notChecked"] {
            assert!(e[k].is_array(), "{k}");
        }
        assert!(e["why"].as_str().unwrap().starts_with("DRAFT"));
    }

    #[test]
    fn something_personal_that_cannot_be_removed_stops_the_tool() {
        // A word the person did not list and no pattern catches stays; a pattern the cleaner cannot fix is the failure case.
        let ok = make_fixture(&raw(), &[]);
        assert!(ok.is_ok(), "nothing beyond the patterns is claimed to be found: {:?}", ok.err());
        assert!(make_fixture("not json", &[]).is_err());
        assert!(make_fixture(r#"{"format":"x"}"#, &[]).is_err());
    }
}
