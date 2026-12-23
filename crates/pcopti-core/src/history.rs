//! "What changed since it was fine?" The scanner keeps a small snapshot after each scan: the handful of facts
//! that say what is installed (Windows build, BIOS, graphics and Wi-Fi drivers). Comparing snapshots, and PC-Opti's
//! own change log, gives a dated list of what changed, and the person can mark one snapshot "PC was fine here".
//!
//! Honest limits, kept in the code and shown with the result:
//! - A change found by comparing two snapshots happened *some time between those two scans*; the date shown is
//!   the later scan, and the event says so (`approximate`).
//! - Windows updates are only seen as a changed Windows build number, not as a list of updates.
//! - A change just before a problem is a suspect, never proof of a cause.
//! - Times are local "YYYY-MM-DD HH:MM:SS" text, the same layout as the change log, so they compare as text.
//!
//! Nothing here reads the PC or the registry except through the `Registry` trait given to `reset_tweaks`, and
//! nothing here changes anything: re-applying a reset tweak is the person's choice, through the normal dialog.

use crate::journal::Journal;
use crate::registry::{show, Registry};
use crate::scan::{FactFile, FactState};
use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::collections::BTreeMap;

/// How many snapshots are kept (the plan says the last 20).
pub const KEEP: usize = 20;

/// Facts a snapshot remembers, exactly or as a prefix ending in `#` (one per adapter).
const TRACKED: &[&str] = &[
    "sys.windows.build",
    "sys.bios.version",
    "sys.bios.date",
    "sys.gpu.name#",
    "sys.gpu.driver_version#",
    "wifi.adapter.model#",
    "wifi.adapter.driver_version#",
    "wifi.adapter.driver_date#",
];

fn tracked(id: &str) -> bool {
    TRACKED.iter().any(|t| if t.ends_with('#') { id.starts_with(t) } else { id == *t })
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Snapshot {
    /// Local time of the scan, "YYYY-MM-DD HH:MM:SS".
    pub taken_at: String,
    pub facts: BTreeMap<String, String>,
    /// "PC was fine here", chosen by the person.
    #[serde(default)]
    pub fine: bool,
    /// The findings of that scan: rule id to its evidence (fact names and counts only). Scans saved before this
    /// field existed have `findings_saved` false, so a comparison says "not saved" rather than "no findings".
    #[serde(default)]
    pub findings: BTreeMap<String, Vec<String>>,
    #[serde(default)]
    pub findings_saved: bool,
}

impl Snapshot {
    /// Remembers which findings this scan had, so two scans can be compared later.
    pub fn with_findings(mut self, report: &crate::scan::Report) -> Snapshot {
        self.findings = report.findings.iter().map(|f| (f.rule.to_string(), f.evidence.clone())).collect();
        self.findings_saved = true;
        self
    }
}

/// The tracked facts of one scan. Only facts that were read and are text or numbers are kept; one that could
/// not be read is left out, so it never looks like a change.
pub fn snapshot_of(file: &FactFile, taken_at: &str) -> Snapshot {
    let mut facts = BTreeMap::new();
    for f in &file.facts {
        if f.state != FactState::Ok || !tracked(&f.id) {
            continue;
        }
        let text = match &f.value {
            Some(Value::String(s)) if !s.trim().is_empty() => s.trim().to_string(),
            Some(Value::Number(n)) => n.to_string(),
            _ => continue,
        };
        facts.insert(f.id.clone(), text);
    }
    Snapshot { taken_at: taken_at.to_string(), facts, fine: false, findings: BTreeMap::new(), findings_saved: false }
}

#[derive(Default, Debug, Serialize, Deserialize)]
pub struct History {
    /// Newest first.
    pub snapshots: Vec<Snapshot>,
}

impl History {
    /// A missing file is an empty history. A file that cannot be read or parsed is an error, so nothing about to
    /// be saved overwrites history that could not be read.
    pub fn try_load(path: &std::path::Path) -> Result<History, String> {
        match std::fs::read_to_string(path) {
            Ok(s) => serde_json::from_str(&s).map_err(|e| format!("The scan history could not be read ({e}); it was left as it is")),
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(History::default()),
            Err(e) => Err(format!("The scan history could not be read ({e}); it was left as it is")),
        }
    }

    pub fn save(&self, path: &std::path::Path) -> Result<(), String> {
        crate::data_backup::guard(path)?;
        let text = serde_json::to_string_pretty(self).map_err(|e| e.to_string())?;
        crate::atomic::write(path, text.as_bytes())
    }

    /// Adds a snapshot as the newest. Beyond `KEEP` the oldest go, but the one marked fine is never dropped.
    pub fn push(&mut self, s: Snapshot) {
        self.snapshots.insert(0, s);
        while self.snapshots.len() > KEEP {
            match self.snapshots.iter().rposition(|x| !x.fine) {
                Some(i) => { self.snapshots.remove(i); }
                None => break,
            }
        }
    }

    /// Marks one snapshot as "PC was fine here" and clears the mark from the others. False if it is not there.
    pub fn mark_fine(&mut self, taken_at: &str) -> bool {
        if !self.snapshots.iter().any(|s| s.taken_at == taken_at) {
            return false;
        }
        for s in &mut self.snapshots {
            s.fine = s.taken_at == taken_at;
        }
        true
    }

    pub fn clear_fine(&mut self) {
        for s in &mut self.snapshots {
            s.fine = false;
        }
    }

    pub fn fine(&self) -> Option<&Snapshot> {
        self.snapshots.iter().find(|s| s.fine)
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "kebab-case")]
pub enum Kind {
    Windows,
    Bios,
    GraphicsDriver,
    WifiDriver,
    /// PC-Opti changed a setting (from its own change log).
    OurChange,
    /// PC-Opti put a setting back.
    OurRevert,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Event {
    /// Local time. For a change found by comparing scans, the time of the later scan.
    pub at: String,
    pub kind: Kind,
    pub title: String,
    pub detail: String,
    /// For PC-Opti's own changes: which tweak, so the screen can show its name.
    pub tweak_id: Option<String>,
    /// True when the change happened some time between two scans, so `at` is only a latest possible time.
    pub approximate: bool,
}

/// What a tracked fact is, in words, and the kind of event a change in it makes.
fn describe(id: &str) -> (Kind, &'static str) {
    if id == "sys.windows.build" {
        (Kind::Windows, "Windows build")
    } else if id.starts_with("sys.bios.") {
        (Kind::Bios, if id.ends_with("date") { "BIOS date" } else { "BIOS version" })
    } else if id.starts_with("sys.gpu.") {
        (Kind::GraphicsDriver, if id.contains("driver_version") { "Graphics driver" } else { "Graphics card" })
    } else if id.contains("driver_date") {
        (Kind::WifiDriver, "Wi-Fi driver date")
    } else if id.contains("driver_version") {
        (Kind::WifiDriver, "Wi-Fi driver")
    } else {
        (Kind::WifiDriver, "Wi-Fi adapter")
    }
}

/// True when the build number itself changed ("26100.7623" to "26200.1000"), which is what a new
/// Windows version does; a change after the dot alone is the monthly update's revision.
fn is_feature_update(was: &str, now: &str) -> bool {
    // Only the "build.revision" shape counts; anything else is left as a plain change.
    let major = |s: &str| s.split_once('.').and_then(|(m, _)| m.parse::<u32>().ok());
    matches!((major(was), major(now)), (Some(a), Some(b)) if a != b)
}

/// The changes from `older` to `newer`: what differs, appears or disappears among the tracked facts. A fact
/// present on only one side is reported as added or removed, since a driver or card really can come or go.
pub fn changes_between(older: &Snapshot, newer: &Snapshot) -> Vec<Event> {
    let mut out = Vec::new();
    let ids: std::collections::BTreeSet<&String> = older.facts.keys().chain(newer.facts.keys()).collect();
    for id in ids {
        let (kind, what) = describe(id);
        let (was, now) = (older.facts.get(id), newer.facts.get(id));
        let (title, detail) = match (was, now) {
            (Some(a), Some(b)) if a != b && id == "sys.windows.build" && is_feature_update(a, b) => ("Windows feature update".to_string(), format!("Build {a} to {b}. A new Windows version can reset settings, so changes after this date may trace back to it.")),
            (Some(a), Some(b)) if a != b => (format!("{what} changed"), format!("{a} to {b}")),
            (None, Some(b)) => (format!("{what} appeared"), b.clone()),
            (Some(a), None) => (format!("{what} is no longer reported"), format!("it was {a}")),
            _ => continue,
        };
        out.push(Event { at: newer.taken_at.clone(), kind, title, detail, tweak_id: None, approximate: true });
    }
    out
}

/// Every dated change, newest first: differences between consecutive scans plus PC-Opti's own changes and
/// put-backs from the change log. Entries still pending (the PC stopped mid-write) are not listed as done.
pub fn timeline(history: &History, journal: &Journal) -> Vec<Event> {
    let mut out = Vec::new();
    for pair in history.snapshots.windows(2) {
        out.extend(changes_between(&pair[1], &pair[0]));
    }
    for e in journal.entries.iter().filter(|e| !e.pending) {
        out.push(Event {
            at: e.time.clone(),
            kind: if e.reverted { Kind::OurRevert } else { Kind::OurChange },
            title: if e.reverted { "PC-Opti put a setting back".into() } else { "PC-Opti changed a setting".into() },
            detail: format!("{} to {}", e.before_text(), e.after),
            tweak_id: Some(e.tweak_id.clone()),
            approximate: false,
        });
    }
    out.sort_by(|a, b| b.at.cmp(&a.at).then(a.title.cmp(&b.title)));
    out
}

/// What differs between the snapshot marked fine and the newest one. None when nothing is marked or there is
/// only that snapshot.
pub fn since_fine(history: &History) -> Option<(String, Vec<Event>)> {
    let fine = history.fine()?;
    let newest = history.snapshots.first()?;
    if newest.taken_at == fine.taken_at {
        return None;
    }
    Some((fine.taken_at.clone(), changes_between(fine, newest)))
}

/// A setting PC-Opti changed that is no longer as it left it.
#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ResetTweak {
    pub tweak_id: String,
    pub set_at: String,
    /// What the setting is now.
    pub now: String,
    /// What PC-Opti set it to.
    pub wanted: String,
    /// A Windows build change seen after the setting was changed, which is the usual reason; None when no such
    /// change was seen. Only ever a suspect: the build change could be a coincidence.
    pub after_windows_change: Option<String>,
}

/// PC-Opti changes that are still in the log (not undone) but whose setting no longer holds the value PC-Opti set.
/// Only the newest log entry for each setting counts, and a setting that cannot be read is skipped rather than
/// reported as reset.
pub fn reset_tweaks(history: &History, journal: &Journal, reg: &dyn Registry) -> Vec<ResetTweak> {
    let mut seen = std::collections::HashSet::new();
    let mut out = Vec::new();
    for e in &journal.entries {
        if e.pending || !seen.insert(e.target()) {
            continue;
        }
        if e.reverted {
            continue;
        }
        let Ok(now) = reg.get(e.hive, &e.path, &e.name) else { continue };
        if now.as_ref() == Some(&e.after) {
            continue;
        }
        let after_windows_change = history
            .snapshots
            .windows(2)
            .filter(|p| p[0].taken_at > e.time)
            .find_map(|p| changes_between(&p[1], &p[0]).into_iter().find(|c| c.kind == Kind::Windows).map(|c| format!("{} ({})", c.detail, p[0].taken_at)));
        out.push(ResetTweak { tweak_id: e.tweak_id.clone(), set_at: e.time.clone(), now: show(&now), wanted: e.after.to_string(), after_windows_change });
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::journal::JournalEntry;
    use crate::registry::{Hive, MemoryRegistry, RegValue};

    fn snap(at: &str, f: &[(&str, &str)]) -> Snapshot {
        Snapshot { taken_at: at.into(), facts: f.iter().map(|(k, v)| (k.to_string(), v.to_string())).collect(), fine: false, findings: BTreeMap::new(), findings_saved: false }
    }

    fn entry(time: &str, tweak: &str, after: u32, reverted: bool) -> JournalEntry {
        JournalEntry {
            id: format!("e-{time}"),
            time: time.into(),
            tweak_id: tweak.into(),
            hive: Hive::Hklm,
            path: "SOFTWARE\\X".into(),
            name: "V".into(),
            before: Some(RegValue::Dword(0)),
            after: RegValue::Dword(after),
            reverted,
            pending: false,
        }
    }

    #[test]
    fn a_snapshot_keeps_only_tracked_facts_that_were_read() {
        let file: FactFile = serde_json::from_str(r#"{"format":"pcopti.facts","version":1,"facts":[
            {"id":"sys.windows.build","value":"26200.7309","state":"ok"},
            {"id":"sys.bios.version","value":"F5","state":"error"},
            {"id":"sys.gpu.driver_version#gpu-1","value":"32.0.15.6094","state":"ok"},
            {"id":"sys.ram.total","value":1,"state":"ok"},
            {"id":"wifi.adapter.model#adapter-1","value":"   ","state":"ok"},
            {"id":"sys.bios.date","value":20250101,"state":"ok"}]}"#).unwrap();
        let s = snapshot_of(&file, "2026-12-22 10:00:00");
        assert_eq!(s.facts.keys().map(String::as_str).collect::<Vec<_>>(), ["sys.bios.date", "sys.gpu.driver_version#gpu-1", "sys.windows.build"]);
        assert!(!s.fine);
    }

    #[test]
    fn a_fact_that_could_not_be_read_is_never_a_change() {
        let a = snap("2026-12-20 10:00:00", &[("sys.windows.build", "1.1"), ("sys.bios.version", "F5")]);
        let b = snap("2026-12-21 10:00:00", &[("sys.windows.build", "1.1")]);
        // The BIOS fact is simply missing in the second scan: reported as "no longer reported", not as a new BIOS.
        let c = changes_between(&a, &b);
        assert_eq!(c.len(), 1);
        assert_eq!(c[0].title, "BIOS version is no longer reported");
        assert_eq!(c[0].kind, Kind::Bios);
        assert!(c[0].approximate);
    }

    #[test]
    fn differences_are_named_in_words() {
        let a = snap("2026-12-20 10:00:00", &[("sys.windows.build", "26100.1"), ("wifi.adapter.driver_version#adapter-1", "1.0")]);
        let b = snap("2026-12-21 10:00:00", &[("sys.windows.build", "26200.2"), ("wifi.adapter.driver_version#adapter-1", "2.0"), ("sys.gpu.name#gpu-1", "RTX")]);
        let c = changes_between(&a, &b);
        let titles: Vec<_> = c.iter().map(|e| (e.title.as_str(), e.detail.as_str())).collect();
        assert!(titles.contains(&("Windows feature update", "Build 26100.1 to 26200.2. A new Windows version can reset settings, so changes after this date may trace back to it.")));
        assert!(titles.contains(&("Wi-Fi driver changed", "1.0 to 2.0")));
        assert!(titles.contains(&("Graphics card appeared", "RTX")));
        assert!(changes_between(&b, &b).is_empty());
    }

    #[test]
    fn history_keeps_twenty_and_never_drops_the_fine_one() {
        let mut h = History::default();
        for i in 0..5 {
            h.push(snap(&format!("2026-12-0{} 10:00:00", i + 1), &[("sys.windows.build", "1")]));
        }
        assert!(h.mark_fine("2026-12-01 10:00:00"));
        for i in 0..30 {
            h.push(snap(&format!("2026-12-{:02} 11:00:00", i % 28 + 2), &[("sys.windows.build", "1")]));
        }
        assert_eq!(h.snapshots.len(), KEEP);
        assert_eq!(h.fine().unwrap().taken_at, "2026-12-01 10:00:00", "the one marked fine survives");
        assert!(!h.mark_fine("nope"));
        assert_eq!(h.snapshots.iter().filter(|s| s.fine).count(), 1);
    }

    #[test]
    fn since_fine_lists_what_differs_from_the_marked_scan() {
        let mut h = History::default();
        h.push(snap("2026-12-10 10:00:00", &[("sys.windows.build", "1"), ("sys.gpu.driver_version#gpu-1", "A")]));
        assert!(since_fine(&h).is_none(), "nothing marked");
        h.mark_fine("2026-12-10 10:00:00");
        assert!(since_fine(&h).is_none(), "the newest scan is the fine one");
        h.push(snap("2026-12-15 10:00:00", &[("sys.windows.build", "1"), ("sys.gpu.driver_version#gpu-1", "B")]));
        let (when, changes) = since_fine(&h).unwrap();
        assert_eq!(when, "2026-12-10 10:00:00");
        assert_eq!(changes.len(), 1);
        assert_eq!(changes[0].detail, "A to B");
    }

    #[test]
    fn the_timeline_merges_scan_changes_and_pc_opti_changes_newest_first() {
        let mut h = History::default();
        h.push(snap("2026-12-10 10:00:00", &[("sys.windows.build", "1")]));
        h.push(snap("2026-12-20 10:00:00", &[("sys.windows.build", "2")]));
        let mut j = Journal::default();
        j.entries.push(entry("2026-12-15 09:00:00", "hags", 1, false));
        j.entries.push(entry("2026-12-25 09:00:00", "hags", 1, true));
        let mut pending = entry("2026-12-26 09:00:00", "hags", 1, false);
        pending.pending = true;
        j.entries.push(pending);
        let t = timeline(&h, &j);
        let kinds: Vec<_> = t.iter().map(|e| e.kind).collect();
        assert_eq!(kinds, [Kind::OurRevert, Kind::Windows, Kind::OurChange], "{t:?}");
        assert!(!t[0].approximate && t[1].approximate);
    }

    #[test]
    fn a_new_windows_version_is_called_a_feature_update_and_a_new_revision_is_not() {
        let a = snap("2026-12-20 10:00:00", &[("sys.windows.build", "26100.7623")]);
        let feature = snap("2026-12-21 10:00:00", &[("sys.windows.build", "26200.1000")]);
        let monthly = snap("2026-12-21 10:00:00", &[("sys.windows.build", "26100.7840")]);
        let e = changes_between(&a, &feature);
        assert_eq!((e[0].kind, e[0].title.as_str()), (Kind::Windows, "Windows feature update"));
        assert!(e[0].detail.contains("26100.7623 to 26200.1000"));
        let m = changes_between(&a, &monthly);
        assert_eq!(m[0].title, "Windows build changed");
        assert_eq!(m[0].detail, "26100.7623 to 26100.7840");
    }

    #[test]
    fn a_setting_that_no_longer_holds_is_a_reset_and_names_a_windows_change_after_it() {
        let mut h = History::default();
        h.push(snap("2026-12-10 10:00:00", &[("sys.windows.build", "1")]));
        h.push(snap("2026-12-20 10:00:00", &[("sys.windows.build", "2")]));
        let mut j = Journal::default();
        j.entries.push(entry("2026-12-15 09:00:00", "hags", 1, false));
        let mut reg = MemoryRegistry::default();
        reg.values.insert((Hive::Hklm, "SOFTWARE\\X".into(), "V".into()), RegValue::Dword(0));
        let r = reset_tweaks(&h, &j, &reg);
        assert_eq!(r.len(), 1);
        assert_eq!(r[0].now, "0");
        assert!(r[0].after_windows_change.as_deref().unwrap().starts_with("1 to 2"));
        // Still as PC-Opti set it: not a reset.
        reg.values.insert((Hive::Hklm, "SOFTWARE\\X".into(), "V".into()), RegValue::Dword(1));
        assert!(reset_tweaks(&h, &j, &reg).is_empty());
        // Removed: a reset.
        reg.values.clear();
        assert_eq!(reset_tweaks(&h, &j, &reg)[0].now, "(not set)");
    }

    #[test]
    fn a_reset_without_a_windows_change_after_it_does_not_blame_windows() {
        let mut h = History::default();
        h.push(snap("2026-12-10 10:00:00", &[("sys.windows.build", "1")]));
        h.push(snap("2026-12-20 10:00:00", &[("sys.windows.build", "2")]));
        let mut j = Journal::default();
        j.entries.push(entry("2026-12-21 09:00:00", "hags", 1, false)); // set after the build change
        let reg = MemoryRegistry::default();
        assert_eq!(reset_tweaks(&h, &j, &reg)[0].after_windows_change, None);
    }

    #[test]
    fn undone_pending_and_older_entries_are_not_resets() {
        let h = History::default();
        let mut j = Journal::default();
        let mut newest = entry("2026-12-16 09:00:00", "hags", 1, true); // undone later
        newest.id = "n".into();
        let older = entry("2026-12-15 09:00:00", "hags", 1, false); // older entry for the same setting
        let mut pend = entry("2026-12-17 09:00:00", "hags", 1, false);
        pend.pending = true;
        j.entries = vec![pend, newest, older];
        assert!(reset_tweaks(&h, &j, &MemoryRegistry::default()).is_empty());
    }

    #[test]
    fn a_damaged_history_file_is_an_error_and_a_missing_one_is_empty() {
        let dir = std::env::temp_dir().join(format!("pcopti-history-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let p = dir.join("scan-history.json");
        let _ = std::fs::remove_file(&p);
        assert!(History::try_load(&p).unwrap().snapshots.is_empty());
        let mut h = History::default();
        h.push(snap("2026-12-10 10:00:00", &[("sys.windows.build", "1")]));
        h.save(&p).unwrap();
        assert_eq!(History::try_load(&p).unwrap().snapshots.len(), 1);
        std::fs::write(&p, "not json").unwrap();
        assert!(History::try_load(&p).is_err());
    }
}
