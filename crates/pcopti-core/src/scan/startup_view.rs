//! Programs that start with Windows, with who signed each file, from the collector's `startup.entry#N` facts.
//!
//! This is information, never a verdict: "no signature" is shown as a fact (many Windows files carry their
//! signature in a catalog, not in the file, and small honest programs are often unsigned), and no entry is
//! called good or bad. The signature is read from the file with no online check, so "signed" here means a
//! signature is present and names a publisher, not that it was verified.

use super::fact::Facts;
use serde::Serialize;

/// At most this many entries are returned.
const MAX_ENTRIES: usize = 60;

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct StartupEntry {
    /// The name the entry has in the Run key.
    pub name: String,
    /// The program's file name only, never its folder.
    pub program: Option<String>,
    /// Which Run key it came from: "HKLM Run", "HKLM Run (32-bit)" or "HKCU Run".
    pub from: String,
    /// "embedded" (a signature is in the file), "none" (no embedded signature), "missing" (the file is not there)
    /// or "unknown" (the command could not be read as a program, or the file could not be opened).
    pub signature: String,
    /// The name on the signing certificate, when there is one.
    pub publisher: Option<String>,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct StartupList {
    /// False when the Run keys could not be read; then there are no entries and that means "not checked".
    pub checked: bool,
    pub entries: Vec<StartupEntry>,
}

pub fn startup_entries(facts: &Facts) -> StartupList {
    let mut ids: Vec<(u32, &str)> = facts
        .ids()
        .copied()
        .filter_map(|id| Some((id.strip_prefix("startup.entry#")?.parse::<u32>().ok()?, id)))
        .collect();
    ids.sort();
    // Read means at least one entry, or the "none found" marker, was read. A denied or failed read is "not checked".
    if !ids.iter().any(|(_, id)| facts.is_read(id)) {
        return StartupList { checked: false, entries: vec![] };
    }
    let entries = ids
        .iter()
        .filter_map(|(_, id)| {
            let v = facts.value(id)?;
            let text = |k: &str| v.get(k).and_then(|x| x.as_str()).map(str::to_string).filter(|s| !s.is_empty());
            Some(StartupEntry { name: text("name")?, program: text("program"), from: text("from")?, signature: text("signature").unwrap_or_else(|| "unknown".into()), publisher: text("publisher") })
        })
        .take(MAX_ENTRIES)
        .collect();
    StartupList { checked: true, entries }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::scan::{parse_time, FactFile};
    use serde_json::json;

    fn list(facts: serde_json::Value) -> StartupList {
        let mut facts = facts;
        for f in facts.as_array_mut().unwrap() {
            f.as_object_mut().unwrap().entry("readAt").or_insert(json!("2026-12-22T12:00:00Z"));
        }
        let file: FactFile = serde_json::from_value(json!({"format":"pcopti.facts","version":1,"facts":facts})).unwrap();
        startup_entries(&Facts::new(&file, parse_time("2026-12-22T12:00:00Z").unwrap()))
    }

    #[test]
    fn entries_keep_the_file_name_and_the_signer_and_no_verdict() {
        let l = list(json!([
            {"id":"startup.entry#2","state":"ok","value":{"name":"Tool","program":"tool.exe","from":"HKCU Run","signature":"none","publisher":null}},
            {"id":"startup.entry#1","state":"ok","value":{"name":"Steam","program":"steam.exe","from":"HKLM Run","signature":"embedded","publisher":"Valve Corporation"}},
        ]));
        assert!(l.checked);
        assert_eq!(l.entries.len(), 2);
        assert_eq!(l.entries[0].name, "Steam", "in the collector's order");
        assert_eq!(l.entries[0].publisher.as_deref(), Some("Valve Corporation"));
        assert_eq!(l.entries[1].signature, "none");
        assert_eq!(l.entries[1].publisher, None);
    }

    #[test]
    fn no_entries_found_is_checked_and_a_failed_read_is_not() {
        let none = list(json!([{"id":"startup.entry#0","state":"not_set","value":null}]));
        assert!(none.checked && none.entries.is_empty());
        let failed = list(json!([{"id":"startup.entry#0","state":"error","value":null}]));
        assert!(!failed.checked && failed.entries.is_empty());
        assert!(!list(json!([])).checked);
    }

    #[test]
    fn a_row_with_no_name_is_dropped_and_a_missing_signature_reads_unknown() {
        let l = list(json!([
            {"id":"startup.entry#1","state":"ok","value":{"program":"a.exe","from":"HKLM Run"}},
            {"id":"startup.entry#2","state":"ok","value":{"name":"B","from":"HKLM Run"}},
        ]));
        assert_eq!(l.entries.len(), 1);
        assert_eq!(l.entries[0].signature, "unknown");
    }
}
