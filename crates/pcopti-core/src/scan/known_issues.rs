//! Known-issue matcher: a small list shipped with the app of problems other people have reported for a specific
//! Windows build, driver or setting, matched against the facts of a scan. Format and rules: `known-issues-format.md`.
//!
//! Local only: this module parses text it is given and reads the scan's facts. It makes no network call and offers
//! no change. An entry that is out of date never fires as current, an entry that needs a fact that was not read is
//! "not checked", and a list with a bad entry is refused as a whole so a typo cannot silently drop checks.

use super::fact::{parse_time, Facts, Time};
use serde::Deserialize;
use serde_json::Value;
use std::cmp::Ordering;

const MAX_DEPTH: usize = 3;
const MAX_CONDITIONS: usize = 12;
/// How far back an event group is counted for `count_ge`.
const EVENT_DAYS: i64 = 30;

#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields, rename_all = "camelCase")]
pub struct IssueFile {
    pub format: String,
    pub version: u32,
    /// Date the list was last checked, "YYYY-MM-DD".
    pub checked_on: String,
    pub issues: Vec<Issue>,
}

#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields, rename_all = "camelCase")]
pub struct Issue {
    pub id: String,
    pub title: String,
    pub summary: String,
    pub when: Cond,
    pub severity: String,
    pub advice: Vec<String>,
    pub source: Source,
    /// "YYYY-MM-DD". Required: an entry with none is refused.
    pub expires: String,
    /// A version at or below which this PC no longer has the problem, compared as a dotted version against `fixed_fact`.
    #[serde(default)]
    pub fixed_in: Option<String>,
    #[serde(default)]
    pub fixed_fact: Option<String>,
    /// Where the fix was announced. An entry may only say "fixed" or "resolved" with this: a problem that
    /// merely disappeared from a later list is not a fix (vendor lists are partial).
    #[serde(default)]
    pub fixed_source: Option<Source>,
    /// The newest release, update or notes version in which the source still listed the problem
    /// ("KB5074109", "GeForce 595.59 notes"). Required, so a reader can see how old the evidence is.
    pub last_seen_in: String,
    /// The source's own bullet, word for word, when the source is a release-notes list.
    #[serde(default)]
    pub bullet: Option<String>,
    /// For vendor release notes that name a card series, never a model ("Radeon RX 7000 Series").
    #[serde(default)]
    pub series: Option<String>,
    /// The game the source names, if any.
    #[serde(default)]
    pub game: Option<String>,
}

#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Source {
    pub title: String,
    pub url: String,
    pub date: String,
}

#[derive(Clone, Debug, Deserialize)]
#[serde(untagged)]
pub enum Cond {
    All { all: Vec<Cond> },
    Any { any: Vec<Cond> },
    Leaf(Leaf),
}

#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Leaf {
    pub fact: String,
    pub op: String,
    #[serde(default)]
    pub value: Option<Value>,
}

/// Result of one condition or one entry.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Match {
    Yes,
    No,
    /// A fact it needs was not read, so nothing can be said either way.
    NotChecked,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Status {
    /// Matched and not out of date.
    Reported,
    /// Matched, but past its expiry: shown as possibly out of date, never ranked as current.
    MaybeOutOfDate,
    NotMatched,
    NotChecked,
    /// The PC already has the version that fixes it.
    Fixed,
}

#[derive(Clone, Debug)]
pub struct Result<'a> {
    pub issue: &'a Issue,
    pub status: Status,
}

const OPS: &[&str] = &["eq", "ne", "lt", "ge", "contains", "in", "count_ge", "present", "absent"];

fn is_date(s: &str) -> bool {
    parse_time(&format!("{s}T00:00:00Z")).is_some()
}

fn depth_and_count(c: &Cond, depth: usize, count: &mut usize) -> Result2 {
    if depth > MAX_DEPTH {
        return Err("a condition is nested more than 3 levels deep".into());
    }
    match c {
        Cond::All { all: v } | Cond::Any { any: v } => {
            if v.is_empty() {
                return Err("an all/any has no conditions".into());
            }
            for x in v {
                depth_and_count(x, depth + 1, count)?;
            }
            Ok(())
        }
        Cond::Leaf(l) => {
            *count += 1;
            if !OPS.contains(&l.op.as_str()) {
                return Err(format!("unknown operator \"{}\"", l.op));
            }
            let needs_value = !matches!(l.op.as_str(), "present" | "absent");
            if needs_value && l.value.is_none() {
                return Err(format!("operator {} needs a value", l.op));
            }
            if l.op == "in" && !l.value.as_ref().is_some_and(|v| v.is_array()) {
                return Err("operator in needs a list".into());
            }
            if l.op == "count_ge" && l.value.as_ref().and_then(|v| v.as_u64()).is_none() {
                return Err("operator count_ge needs a whole number".into());
            }
            Ok(())
        }
    }
}

type Result2 = std::result::Result<(), String>;

/// Parses and checks a list. Any problem refuses the whole file, naming the entry.
pub fn parse(text: &str) -> std::result::Result<IssueFile, String> {
    let file: IssueFile = serde_json::from_str(text).map_err(|e| format!("The known-issue list could not be read: {e}"))?;
    if file.format != "pcopti.known-issues" || file.version != 1 {
        return Err("The known-issue list is not in a layout this version understands".into());
    }
    if !is_date(&file.checked_on) {
        return Err("checkedOn is not a date".into());
    }
    let mut ids = std::collections::HashSet::new();
    for i in &file.issues {
        let bad = |why: String| Err(format!("Known issue \"{}\": {why}", i.id));
        if i.id.trim().is_empty() || !ids.insert(i.id.clone()) {
            return bad("its id is empty or used twice".into());
        }
        if !is_date(&i.expires) {
            return bad("expires is missing or not a date".into());
        }
        if !is_date(&i.source.date) || i.source.title.trim().is_empty() || !i.source.url.starts_with("https://") {
            return bad("it needs a source with a title, an https link and a date".into());
        }
        if i.advice.is_empty() || i.title.trim().is_empty() || i.summary.trim().is_empty() {
            return bad("it needs a title, a summary and advice".into());
        }
        if !["info", "warn"].contains(&i.severity.as_str()) {
            return bad("severity must be info or warn".into());
        }
        if i.fixed_in.is_some() != i.fixed_fact.is_some() {
            return bad("fixedIn and fixedFact go together".into());
        }
        if i.last_seen_in.trim().is_empty() {
            return bad("lastSeenIn is missing: say in which release or update the source last listed it".into());
        }
        if let Some(fs) = &i.fixed_source {
            if !is_date(&fs.date) || fs.title.trim().is_empty() || !fs.url.starts_with("https://") {
                return bad("fixedSource needs a title, an https link and a date".into());
            }
        }
        if i.fixed_in.is_some() && i.fixed_source.is_none() {
            return bad("fixedIn needs a fixedSource: a problem that left a list was not necessarily fixed".into());
        }
        // The text may only claim a fix when a source for the fix is given.
        if i.fixed_source.is_none() {
            let text = format!("{} {} {}", i.title, i.summary, i.advice.join(" ")).to_lowercase();
            for word in ["has been fixed", "was fixed", "is fixed", "fixed in", "resolved", "no longer affected", "is gone"] {
                if text.contains(word) {
                    return bad(format!("it says \"{word}\" without a fixedSource"));
                }
            }
        }
        // Vendor notes name a series, not a model: the wording must say it may affect, not that it does.
        if i.series.is_some() && !i.title.to_lowercase().starts_with("may affect") {
            return bad("an entry for a card series must be titled \"May affect ...\"".into());
        }
        let mut n = 0;
        if let Err(e) = depth_and_count(&i.when, 1, &mut n) {
            return bad(e);
        }
        if n > MAX_CONDITIONS {
            return bad(format!("it has {n} conditions, more than {MAX_CONDITIONS}"));
        }
    }
    Ok(file)
}

/// Dotted versions compared part by part as numbers. None if either is not a dotted number.
pub fn compare_versions(a: &str, b: &str) -> Option<Ordering> {
    let parse = |s: &str| s.trim().split('.').map(|p| p.parse::<u64>().ok()).collect::<Option<Vec<u64>>>();
    let (a, b) = (parse(a)?, parse(b)?);
    let n = a.len().max(b.len());
    for i in 0..n {
        match a.get(i).unwrap_or(&0).cmp(b.get(i).unwrap_or(&0)) {
            Ordering::Equal => continue,
            o => return Some(o),
        }
    }
    Some(Ordering::Equal)
}

fn fact_ids<'a>(f: &Facts<'a>, pattern: &str) -> Vec<&'a str> {
    match pattern.strip_suffix('*') {
        Some(prefix) if prefix.ends_with('#') => {
            let mut v: Vec<&str> = f.ids().copied().filter(|id| id.starts_with(prefix)).collect();
            v.sort_unstable();
            v
        }
        _ => f.ids().copied().filter(|id| *id == pattern).collect(),
    }
}

fn text_of(v: &Value) -> Option<String> {
    match v {
        Value::String(s) => Some(s.clone()),
        Value::Number(n) => Some(n.to_string()),
        Value::Bool(b) => Some(b.to_string()),
        _ => None,
    }
}

fn leaf_one(f: &Facts, id: &str, l: &Leaf) -> Match {
    let Some(fact) = f.get(id) else { return Match::NotChecked };
    if !fact.state.is_read() {
        return Match::NotChecked;
    }
    let yes = |b: bool| if b { Match::Yes } else { Match::No };
    match l.op.as_str() {
        "present" => return yes(f.value(id).is_some()),
        "absent" => return yes(fact.state == super::fact::FactState::NotSet),
        "count_ge" => {
            let need = l.value.as_ref().and_then(|v| v.as_u64()).unwrap_or(u64::MAX) as usize;
            return yes(f.records(id, EVENT_DAYS).len() >= need);
        }
        _ => {}
    }
    // The remaining operators compare a value, which a fact that is "not set" does not have.
    let Some(actual) = f.value(id).and_then(text_of) else { return Match::NotChecked };
    let want = l.value.as_ref().expect("checked when the list was parsed");
    match l.op.as_str() {
        "eq" => yes(text_of(want).is_some_and(|w| same(&actual, &w))),
        "ne" => yes(text_of(want).is_some_and(|w| !same(&actual, &w))),
        "contains" => yes(text_of(want).is_some_and(|w| actual.to_lowercase().contains(&w.to_lowercase()))),
        "in" => yes(want.as_array().is_some_and(|a| a.iter().filter_map(text_of).any(|w| same(&actual, &w)))),
        "lt" | "ge" => {
            let Some(w) = text_of(want) else { return Match::NotChecked };
            // Anything with a dot is a dotted version, compared part by part ("26200.7309" is above
            // "26200.801"); plain decimals are never assumed. Whole numbers compare as numbers.
            let ord = match (actual.parse::<f64>(), w.parse::<f64>()) {
                (Ok(a), Ok(b)) if !actual.contains('.') && !w.contains('.') => a.partial_cmp(&b),
                _ => compare_versions(&actual, &w),
            };
            match ord {
                None => Match::NotChecked,
                Some(o) => yes(if l.op == "lt" { o == Ordering::Less } else { o != Ordering::Less }),
            }
        }
        _ => Match::NotChecked,
    }
}

fn same(a: &str, b: &str) -> bool {
    a.trim().eq_ignore_ascii_case(b.trim())
}

fn leaf(f: &Facts, l: &Leaf) -> Match {
    let ids = fact_ids(f, &l.fact);
    if ids.is_empty() {
        return Match::NotChecked;
    }
    // With a wildcard, any one device matching is a match; a miss only counts if every device was checked.
    let results: Vec<Match> = ids.iter().map(|id| leaf_one(f, id, l)).collect();
    if results.contains(&Match::Yes) {
        Match::Yes
    } else if results.contains(&Match::NotChecked) {
        Match::NotChecked
    } else {
        Match::No
    }
}

fn eval(f: &Facts, c: &Cond) -> Match {
    match c {
        Cond::Leaf(l) => leaf(f, l),
        // A "no" anywhere in an all is a no even if something else was not checked; otherwise any gap is a gap.
        Cond::All { all } => {
            let r: Vec<Match> = all.iter().map(|x| eval(f, x)).collect();
            if r.contains(&Match::No) { Match::No } else if r.contains(&Match::NotChecked) { Match::NotChecked } else { Match::Yes }
        }
        Cond::Any { any } => {
            let r: Vec<Match> = any.iter().map(|x| eval(f, x)).collect();
            if r.contains(&Match::Yes) { Match::Yes } else if r.contains(&Match::NotChecked) { Match::NotChecked } else { Match::No }
        }
    }
}

fn day(s: &str) -> Option<Time> {
    parse_time(&format!("{s}T00:00:00Z"))
}

/// Judges each entry against the scan. An entry is out of date from the day after its `expires` date.
pub fn evaluate<'a>(list: &'a IssueFile, f: &Facts) -> Vec<Result<'a>> {
    list.issues
        .iter()
        .map(|issue| {
            let status = match eval(f, &issue.when) {
                Match::No => Status::NotMatched,
                Match::NotChecked => Status::NotChecked,
                Match::Yes => {
                    let fixed = match (&issue.fixed_in, &issue.fixed_fact) {
                        (Some(v), Some(id)) => f.text(id).and_then(|have| compare_versions(have, v)).is_some_and(|o| o != Ordering::Less),
                        _ => false,
                    };
                    let expired = day(&issue.expires).is_none_or(|e| f.now >= e + 86_400);
                    if fixed { Status::Fixed } else if expired { Status::MaybeOutOfDate } else { Status::Reported }
                }
            };
            Result { issue, status }
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::scan::FactFile;

    fn list(issue_json: &str) -> String {
        format!(r#"{{"format":"pcopti.known-issues","version":1,"checkedOn":"2026-12-22","issues":[{issue_json}]}}"#)
    }

    fn issue(id: &str, when: &str, extra: &str) -> String {
        format!(
            r#"{{"id":"{id}","title":"T","summary":"S","when":{when},"severity":"info","advice":["Do a thing."],
              "source":{{"title":"Notes","url":"https://example.invalid/n","date":"2026-12-01"}},"expires":"2027-03-01","lastSeenIn":"Notes 1.0"{extra}}}"#
        )
    }

    fn facts(json: &str) -> FactFile {
        serde_json::from_str(&format!(r#"{{"format":"pcopti.facts","version":1,"facts":[{json}]}}"#)).unwrap()
    }

    fn now() -> Time {
        parse_time("2026-12-22T12:00:00Z").unwrap()
    }

    fn run(list_json: &str, file: &FactFile, now: Time) -> Vec<Status> {
        let l = parse(list_json).unwrap();
        evaluate(&l, &Facts::new(file, now)).into_iter().map(|r| r.status).collect()
    }

    const DRIVER: &str = r#"{"id":"wifi.adapter.driver_version#adapter-1","value":"1.2.3","state":"ok"}"#;

    #[test]
    fn a_matching_entry_is_reported_and_a_non_matching_one_is_not() {
        let m = list(&issue("a", r#"{"fact":"wifi.adapter.driver_version#*","op":"eq","value":"1.2.3"}"#, ""));
        let n = list(&issue("a", r#"{"fact":"wifi.adapter.driver_version#*","op":"eq","value":"9.9"}"#, ""));
        let f = facts(DRIVER);
        assert_eq!(run(&m, &f, now()), [Status::Reported]);
        assert_eq!(run(&n, &f, now()), [Status::NotMatched]);
    }

    #[test]
    fn an_expired_entry_never_fires_as_current() {
        let m = list(&issue("a", r#"{"fact":"wifi.adapter.driver_version#*","op":"eq","value":"1.2.3"}"#, ""));
        let f = facts(DRIVER);
        let on_last_day = parse_time("2027-03-01T23:59:59Z").unwrap();
        let after = parse_time("2027-03-02T00:00:00Z").unwrap();
        assert_eq!(run(&m, &f, on_last_day), [Status::Reported]);
        assert_eq!(run(&m, &f, after), [Status::MaybeOutOfDate]);
        // An expired entry that does not match stays unmatched; it does not appear at all.
        let n = list(&issue("a", r#"{"fact":"wifi.adapter.driver_version#*","op":"eq","value":"0.0"}"#, ""));
        assert_eq!(run(&n, &f, after), [Status::NotMatched]);
    }

    #[test]
    fn a_list_with_a_bad_entry_is_refused_whole() {
        let ok = issue("ok", r#"{"fact":"x","op":"present"}"#, "");
        let cases = [
            ("no expiry", ok.replace(r#","expires":"2027-03-01""#, "")),
            ("bad expiry", ok.replace("2027-03-01", "soon")),
            ("no source", ok.replace(r#""source":{"title":"Notes","url":"https://example.invalid/n","date":"2026-12-01"},"#, "")),
            ("http source", ok.replace("https://example", "http://example")),
            ("unknown op", ok.replace(r#""op":"present""#, r#""op":"like""#)),
            ("no advice", ok.replace(r#""advice":["Do a thing."]"#, r#""advice":[]"#)),
            ("severity", ok.replace(r#""severity":"info""#, r#""severity":"critical""#)),
            ("fixedIn alone", issue("ok", r#"{"fact":"x","op":"present"}"#, r#","fixedIn":"1.0""#)),
            ("unknown field", ok.replace(r#""id":"ok""#, r#""id":"ok","fixItAutomatically":true"#)),
            ("empty id", ok.replace(r#""id":"ok""#, r#""id":" ""#)),
        ];
        for (name, bad) in cases {
            // Each bad entry alone, so only its own fault can be the reason.
            assert!(parse(&list(&bad)).is_err(), "{name} should be refused");
        }
        // And the unmodified entry is fine, so the cases above fail for the reason they name.
        let dup = list(&format!("{ok},{ok}"));
        assert!(parse(&dup).is_err(), "a repeated id");
        assert!(parse(&list(&ok)).is_ok());
        assert!(parse(&list("")).is_ok(), "an empty list is valid");
    }

    #[test]
    fn the_source_rules_for_vendor_lists_are_enforced_when_the_list_is_read() {
        let when = r#"{"fact":"v","op":"present"}"#;
        let ok = |extra: &str| parse(&list(&issue("a", when, extra)));
        assert!(ok("").is_ok());
        // Where the source last listed it is required.
        let missing = list(&issue("a", when, "")).replace(r#","lastSeenIn":"Notes 1.0""#, "");
        assert!(parse(&missing).unwrap_err().contains("lastSeenIn"));
        let blank = list(&issue("a", when, "")).replace("Notes 1.0", "  ");
        assert!(parse(&blank).is_err());
        // A fix may only be claimed with its own source; disappearing from a later list is not one.
        let fixed_without = ok(r#","fixedIn":"2.0","fixedFact":"v""#);
        assert!(fixed_without.unwrap_err().contains("fixedSource"));
        let fixed_with = ok(r#","fixedIn":"2.0","fixedFact":"v","fixedSource":{"title":"Notes 2.0","url":"https://example.invalid/2","date":"2026-12-10"}"#);
        assert!(fixed_with.is_ok());
        let bad_fix_source = ok(r#","fixedIn":"2.0","fixedFact":"v","fixedSource":{"title":"x","url":"http://example.invalid","date":"2026-12-10"}"#);
        assert!(bad_fix_source.is_err());
        for phrase in ["This has been fixed.", "Resolved in the next release.", "People are no longer affected."] {
            let l = list(&issue("a", when, "")).replace(r#""summary":"S""#, &format!(r#""summary":"{phrase}""#));
            assert!(parse(&l).unwrap_err().contains("without a fixedSource"), "{phrase}");
        }
        // Series entries (AMD notes name a series, never a model) must say "May affect".
        let series = ok(r#","series":"Radeon RX 7000 Series","game":"Some Game","bullet":"Some bullet, word for word.""#);
        assert!(series.unwrap_err().contains("May affect"));
        let titled = list(&issue("a", when, r#","series":"Radeon RX 7000 Series","game":"Some Game""#)).replace(r#""title":"T""#, r#""title":"May affect Radeon RX 7000 Series in Some Game""#);
        assert!(parse(&titled).is_ok());
    }

    #[test]
    fn two_part_versions_compare_part_by_part_not_as_decimals() {
        let cmp = |op: &str, have: &str, want: &str| {
            let m = list(&issue("v", &format!(r#"{{"fact":"v","op":"{op}","value":"{want}"}}"#), ""));
            run(&m, &facts(&format!(r#"{{"id":"v","value":"{have}","state":"ok"}}"#)), now())[0].clone()
        };
        // The four pairs a tester found going the wrong way.
        assert_eq!(cmp("lt", "26200.7309", "26200.801"), Status::NotMatched);
        assert_eq!(cmp("ge", "26200.801", "26200.7309"), Status::NotMatched);
        assert_eq!(cmp("ge", "3.7", "3.10"), Status::NotMatched);
        assert_eq!(cmp("lt", "552.44", "552.9"), Status::NotMatched);
        // And the right way round.
        assert_eq!(cmp("ge", "26200.7309", "26200.801"), Status::Reported);
        assert_eq!(cmp("lt", "26200.801", "26200.7309"), Status::Reported);
        assert_eq!(cmp("lt", "3.7", "3.10"), Status::Reported);
        assert_eq!(cmp("ge", "26200.1", "26100"), Status::Reported);
        assert_eq!(cmp("lt", "9", "10"), Status::Reported, "whole numbers still compare as numbers");
    }

    #[test]
    fn nesting_and_size_limits_are_enforced() {
        let leaf = r#"{"fact":"x","op":"present"}"#;
        let deep = format!(r#"{{"all":[{{"any":[{{"all":[{{"any":[{leaf}]}}]}}]}}]}}"#);
        assert!(parse(&list(&issue("d", &deep, ""))).is_err());
        let many = vec![leaf; 13].join(",");
        assert!(parse(&list(&issue("m", &format!(r#"{{"all":[{many}]}}"#), ""))).is_err());
        let twelve = vec![leaf; 12].join(",");
        assert!(parse(&list(&issue("m", &format!(r#"{{"all":[{twelve}]}}"#), ""))).is_ok());
        assert!(parse(&list(&issue("e", r#"{"all":[]}"#, ""))).is_err());
    }

    #[test]
    fn a_fact_that_was_not_read_is_not_checked_never_matched_or_cleared() {
        let m = list(&issue("a", r#"{"fact":"sys.windows.build","op":"ge","value":"26100"}"#, ""));
        assert_eq!(run(&m, &facts(r#"{"id":"sys.windows.build","value":null,"state":"denied"}"#), now()), [Status::NotChecked]);
        assert_eq!(run(&m, &facts(""), now()), [Status::NotChecked], "a missing fact");
        // One failed condition makes an all a no even when another could not be read; a gap alone is a gap.
        let both = list(&issue("b", r#"{"all":[{"fact":"sys.windows.build","op":"ge","value":"26100"},{"fact":"nope","op":"present"}]}"#, ""));
        assert_eq!(run(&both, &facts(r#"{"id":"sys.windows.build","value":"26200.1","state":"ok"}"#), now()), [Status::NotChecked]);
        assert_eq!(run(&both, &facts(r#"{"id":"sys.windows.build","value":"22000.1","state":"ok"}"#), now()), [Status::NotMatched]);
    }

    #[test]
    fn versions_compare_part_by_part_and_text_numbers_compare_as_numbers() {
        assert_eq!(compare_versions("10.0.26200.7309", "10.0.9"), Some(Ordering::Greater));
        assert_eq!(compare_versions("1.2", "1.2.0"), Some(Ordering::Equal));
        assert_eq!(compare_versions("1.10", "1.9"), Some(Ordering::Greater));
        assert_eq!(compare_versions("abc", "1"), None);
        let ge = list(&issue("a", r#"{"fact":"sys.windows.build","op":"ge","value":"26200.7000"}"#, ""));
        assert_eq!(run(&ge, &facts(r#"{"id":"sys.windows.build","value":"26200.7309","state":"ok"}"#), now()), [Status::Reported]);
        assert_eq!(run(&ge, &facts(r#"{"id":"sys.windows.build","value":"26200.6000","state":"ok"}"#), now()), [Status::NotMatched]);
        let lt = list(&issue("a", r#"{"fact":"sys.ram.total_gb","op":"lt","value":16}"#, ""));
        assert_eq!(run(&lt, &facts(r#"{"id":"sys.ram.total_gb","value":8,"state":"ok"}"#), now()), [Status::Reported]);
    }

    #[test]
    fn wildcards_match_any_device_and_all_must_be_read_to_say_no() {
        let m = list(&issue("a", r#"{"fact":"wifi.adapter.driver_version#*","op":"eq","value":"2.0"}"#, ""));
        let two = facts(&format!(r#"{DRIVER},{{"id":"wifi.adapter.driver_version#adapter-2","value":"2.0","state":"ok"}}"#));
        assert_eq!(run(&m, &two, now()), [Status::Reported]);
        let one_unread = facts(&format!(r#"{DRIVER},{{"id":"wifi.adapter.driver_version#adapter-2","value":null,"state":"error"}}"#));
        assert_eq!(run(&m, &one_unread, now()), [Status::NotChecked]);
    }

    #[test]
    fn event_counts_contains_in_any_and_absent_work() {
        let events = r#"{"id":"wifi.disconnected","value":{"count":3,"truncated":false,"records":[
            {"at":"2026-12-21T10:00:00Z","eventId":1,"data":{}},{"at":"2026-12-20T10:00:00Z","eventId":1,"data":{}},{"at":"2026-12-19T10:00:00Z","eventId":1,"data":{}}]},"state":"ok"}"#;
        let f = facts(&format!("{DRIVER},{events},{}", r#"{"id":"gpu.config.tdr_level","value":null,"state":"not_set"}"#));
        let c = |cond: &str| run(&list(&issue("a", cond, "")), &f, now())[0].clone();
        assert_eq!(c(r#"{"fact":"wifi.disconnected","op":"count_ge","value":3}"#), Status::Reported);
        assert_eq!(c(r#"{"fact":"wifi.disconnected","op":"count_ge","value":4}"#), Status::NotMatched);
        assert_eq!(c(r#"{"fact":"wifi.adapter.driver_version#*","op":"contains","value":"1.2"}"#), Status::Reported);
        assert_eq!(c(r#"{"fact":"wifi.adapter.driver_version#*","op":"in","value":["0.1","1.2.3"]}"#), Status::Reported);
        assert_eq!(c(r#"{"fact":"gpu.config.tdr_level","op":"absent"}"#), Status::Reported);
        assert_eq!(c(r#"{"fact":"gpu.config.tdr_level","op":"present"}"#), Status::NotMatched);
        assert_eq!(c(r#"{"any":[{"fact":"nope","op":"present"},{"fact":"wifi.disconnected","op":"count_ge","value":1}]}"#), Status::Reported);
    }

    #[test]
    fn an_entry_whose_fix_is_already_installed_is_not_shown() {
        let m = list(&issue("a", r#"{"fact":"wifi.adapter.driver_version#*","op":"eq","value":"1.2.3"}"#, r#","fixedIn":"1.2.0","fixedFact":"sys.windows.build","fixedSource":{"title":"Release notes 1.2.0","url":"https://example.invalid/1.2.0","date":"2026-12-10"}"#));
        let f = facts(&format!(r#"{DRIVER},{{"id":"sys.windows.build","value":"1.3","state":"ok"}}"#));
        assert_eq!(run(&m, &f, now()), [Status::Fixed]);
        let g = facts(&format!(r#"{DRIVER},{{"id":"sys.windows.build","value":"1.1","state":"ok"}}"#));
        assert_eq!(run(&m, &g, now()), [Status::Reported]);
    }
}

/// The list that ships with the app. Hand-written, each entry with a source and an expiry; a test
/// refuses a list that does not parse, so a typo here cannot reach a release.
pub const SHIPPED: &str = include_str!("../../assets/known-issues.json");

/// Parses the shipped list.
pub fn shipped() -> std::result::Result<IssueFile, String> {
    parse(SHIPPED)
}

#[cfg(test)]
mod shipped_tests {
    use super::*;
    use crate::scan::FactFile;

    fn facts(json: &str) -> FactFile {
        serde_json::from_str(&format!(r#"{{"format":"pcopti.facts","version":1,"facts":[{json}]}}"#)).unwrap()
    }
    fn now() -> Time {
        parse_time("2026-12-22T12:00:00Z").unwrap()
    }
    fn statuses(f: &FactFile) -> Vec<(String, Status)> {
        let l = shipped().unwrap();
        evaluate(&l, &Facts::new(f, now())).into_iter().map(|r| (r.issue.id.clone(), r.status)).collect()
    }

    #[test]
    fn the_shipped_list_parses_and_every_entry_cites_an_https_source_and_expires_within_four_months() {
        let l = shipped().unwrap();
        assert!(!l.issues.is_empty());
        let checked = day(&l.checked_on).unwrap();
        for i in &l.issues {
            assert!(i.source.url.starts_with("https://"), "{}", i.id);
            assert!(is_date(&i.source.date), "{}", i.id);
            assert!(!i.source.title.is_empty(), "{}", i.id);
            let exp = day(&i.expires).unwrap();
            assert!(exp > checked && exp - checked <= 120 * 86_400, "{} expiry", i.id);
            assert!(matches!(i.severity.as_str(), "info" | "warn"), "{}", i.id);
        }
        let mut ids: Vec<&str> = l.issues.iter().map(|i| i.id.as_str()).collect();
        ids.sort();
        ids.dedup();
        assert_eq!(ids.len(), l.issues.len(), "ids are unique");
    }

    #[test]
    fn the_advice_promises_no_speed_and_gives_no_command() {
        for i in &shipped().unwrap().issues {
            for a in i.advice.iter().chain(std::iter::once(&i.summary)) {
                let a = a.to_lowercase();
                for banned in ["fps", "faster", "boost", "guarantee", "powershell", "cmd.exe", "run this"] {
                    assert!(!a.contains(banned), "{}: {banned}", i.id);
                }
            }
        }
    }

    #[test]
    fn the_windows_update_entry_needs_both_the_build_and_a_geforce_card() {
        let both = facts(r#"{"id":"sys.windows.build","value":"26200.7623","state":"ok"},{"id":"sys.gpu.name#gpu-1","value":"NVIDIA GeForce RTX 4070","state":"ok"}"#);
        assert!(statuses(&both).contains(&("windows.kb5074109-geforce".into(), Status::Reported)));
        let amd = facts(r#"{"id":"sys.windows.build","value":"26200.7623","state":"ok"},{"id":"sys.gpu.name#gpu-1","value":"AMD Radeon RX 7800 XT","state":"ok"}"#);
        assert!(statuses(&amd).contains(&("windows.kb5074109-geforce".into(), Status::NotMatched)));
        let later = facts(r#"{"id":"sys.windows.build","value":"26200.7840","state":"ok"},{"id":"sys.gpu.name#gpu-1","value":"NVIDIA GeForce RTX 4070","state":"ok"}"#);
        assert!(statuses(&later).contains(&("windows.kb5074109-geforce".into(), Status::NotMatched)));
    }

    #[test]
    fn the_driver_entry_matches_only_that_driver_and_is_not_checked_when_it_was_not_read() {
        let hit = facts(r#"{"id":"sys.gpu.name#gpu-1","value":"NVIDIA GeForce RTX 4070","state":"ok"},{"id":"sys.gpu.driver_version#gpu-1","value":"32.0.15.9559","state":"ok"}"#);
        assert!(statuses(&hit).contains(&("nvidia.driver-595-59-fans".into(), Status::Reported)));
        let newer = facts(r#"{"id":"sys.gpu.name#gpu-1","value":"NVIDIA GeForce RTX 4070","state":"ok"},{"id":"sys.gpu.driver_version#gpu-1","value":"32.0.15.9571","state":"ok"}"#);
        assert!(statuses(&newer).contains(&("nvidia.driver-595-59-fans".into(), Status::NotMatched)));
        // The same version string on another maker's card never matches.
        let other = facts(r#"{"id":"sys.gpu.name#gpu-1","value":"Intel(R) Arc(TM) A770","state":"ok"},{"id":"sys.gpu.driver_version#gpu-1","value":"32.0.15.9559","state":"ok"}"#);
        assert!(statuses(&other).contains(&("nvidia.driver-595-59-fans".into(), Status::NotMatched)));
        let none = facts(r#"{"id":"sys.windows.build","value":"26200.7623","state":"ok"}"#);
        assert!(statuses(&none).contains(&("nvidia.driver-595-59-fans".into(), Status::NotChecked)));
    }

    #[test]
    fn the_amd_entries_need_the_series_and_the_driver_and_name_what_amd_listed() {
        let card = |name: &str, ver: &str| facts(&format!(r#"{{"id":"sys.gpu.name#gpu-1","value":"{name}","state":"ok"}},{{"id":"sys.gpu.driver_version#gpu-1","value":"{ver}","state":"ok"}}"#));
        let hit = |f: &FactFile, id: &str| statuses(f).contains(&(id.to_string(), Status::Reported));
        let rx7 = card("AMD Radeon RX 7900 XTX", "32.0.32031.5009");
        assert!(hit(&rx7, "amd.26-12-1-ac-black-flag-rx7000"));
        assert!(hit(&rx7, "amd.26-12-1-overwatch-stutter"));
        // Another series, another driver, or another maker's card never matches.
        assert!(!hit(&card("AMD Radeon RX 6700 XT", "32.0.32031.5009"), "amd.26-12-1-ac-black-flag-rx7000"));
        assert!(!hit(&card("AMD Radeon RX 7900 XTX", "32.0.32033.1000"), "amd.26-12-1-ac-black-flag-rx7000"));
        assert!(!hit(&card("NVIDIA GeForce RTX 4070", "32.0.32031.5009"), "amd.26-12-1-ac-black-flag-rx7000"));
        let rx9 = card("AMD Radeon RX 9070 XT", "32.0.32029.2010");
        assert!(hit(&rx9, "amd.26-11-2-cyberpunk-rx9000") && hit(&rx9, "amd.26-11-2-cod-mwr-rx9000"));
        assert!(hit(&card("AMD Radeon RX 6800", "32.0.21045.29003"), "amd.26-11-2-crimson-desert-rx6000"));
        // Nothing was read about the card: not checked, never "not affected".
        let none = facts(r#"{"id":"sys.windows.build","value":"26200.7623","state":"ok"}"#);
        assert!(statuses(&none).contains(&("amd.26-12-1-ac-black-flag-rx7000".to_string(), Status::NotChecked)));
    }

    #[test]
    fn after_the_expiry_the_entries_never_fire_as_current() {
        let f = facts(r#"{"id":"sys.gpu.name#gpu-1","value":"NVIDIA GeForce RTX 4070","state":"ok"},{"id":"sys.gpu.driver_version#gpu-1","value":"32.0.15.9559","state":"ok"}"#);
        let l = shipped().unwrap();
        let later = parse_time("2027-03-23T00:00:00Z").unwrap();
        let r = evaluate(&l, &Facts::new(&f, later));
        assert!(r.iter().all(|x| x.status != Status::Reported));
    }
}
