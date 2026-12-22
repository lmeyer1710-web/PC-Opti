//! End to end: apply every registry tweak and repair against a fake registry, undo everything, and prove the
//! registry is exactly what it was. Also proves no write goes to the registry without an undo record.

use crate::journal::{apply, revert, revert_tweak, Journal};
use crate::registry::{Hive, MemoryRegistry, RegValue, Registry};
use crate::tweaks::{repair_defs, tweak_defs, TweakDef};

type Key = (Hive, String, String);

/// A registry that remembers every write and delete, so a change with no undo record can be found.
#[derive(Default)]
struct Recording {
    inner: MemoryRegistry,
    writes: Vec<Key>,
}

impl Registry for Recording {
    fn get(&self, hive: Hive, path: &str, name: &str) -> Result<Option<RegValue>, String> {
        self.inner.get(hive, path, name)
    }
    fn set(&mut self, hive: Hive, path: &str, name: &str, value: &RegValue) -> Result<(), String> {
        self.writes.push((hive, path.to_lowercase(), name.to_lowercase()));
        self.inner.set(hive, path, name, value)
    }
    fn delete(&mut self, hive: Hive, path: &str, name: &str) -> Result<(), String> {
        self.writes.push((hive, path.to_lowercase(), name.to_lowercase()));
        self.inner.delete(hive, path, name)
    }
    fn key_exists(&self, hive: Hive, path: &str) -> Result<bool, String> {
        self.inner.key_exists(hive, path)
    }
}

fn all_defs() -> Vec<TweakDef> {
    tweak_defs().into_iter().chain(repair_defs()).collect()
}

/// Tweaks Lathe actually changed and has not undone. A tweak that was already set before Lathe came is not in
/// the log, and "turn off" for it is the separate lost-log path (it returns the value to the Windows default).
fn changed_ids(journal: &Journal) -> Vec<String> {
    let mut v: Vec<String> = Vec::new();
    for e in journal.entries.iter().filter(|e| !e.reverted) {
        if !v.contains(&e.tweak_id) {
            v.push(e.tweak_id.clone());
        }
    }
    v
}

fn ids() -> Vec<String> {
    all_defs().iter().map(|d| d.id.to_string()).collect()
}

/// The ways a PC can look before Lathe touches it.
fn baselines() -> Vec<(&'static str, Vec<(Key, RegValue)>)> {
    let mut other_value = Vec::new();
    let mut wrong_type = Vec::new();
    let mut already_set = Vec::new();
    for d in all_defs() {
        for op in &d.ops {
            let k: Key = (op.hive, op.path.to_string(), op.name.to_string());
            other_value.push((k.clone(), match &op.value {
                RegValue::Dword(n) => RegValue::Dword(n.wrapping_add(3)),
                RegValue::Str(_) if op.kv => RegValue::Str("Other=9;SwapEffectUpgradeEnable=0;Keep=1;".into()),
                RegValue::Str(s) => RegValue::Str(format!("{s}-old")),
                v => v.clone(),
            }));
            wrong_type.push((k.clone(), RegValue::ExpandStr("%windir%\\odd".into())));
            already_set.push((k, op.desired(None)));
        }
    }
    vec![("empty", vec![]), ("other values", other_value), ("wrong value types", wrong_type), ("already at target", already_set)]
}

fn load(base: &[(Key, RegValue)]) -> Recording {
    let mut r = Recording::default();
    for ((h, p, n), v) in base {
        r.inner.values.insert((*h, p.clone(), n.clone()), v.clone());
    }
    r
}

fn snapshot(r: &Recording) -> std::collections::BTreeMap<String, String> {
    r.inner.values.iter().map(|((h, p, n), v)| (format!("{h}\\{p}\\{n}"), format!("{v:?}"))).collect()
}

#[test]
fn restore_everything_brings_back_the_exact_baseline() {
    for (label, base) in baselines() {
        let mut reg = load(&base);
        let before = snapshot(&reg);
        let mut journal = Journal::default();
        apply(&mut reg, &mut journal, &ids(), "2026-12-22 12:00:00").unwrap_or_else(|e| panic!("{label}: {e}"));
        // Undo newest first, entry by entry.
        let entry_ids: Vec<String> = journal.entries.iter().map(|e| e.id.clone()).collect();
        for id in &entry_ids {
            revert(&mut reg, &mut journal, id).unwrap_or_else(|e| panic!("{label}: {e}"));
        }
        assert_eq!(snapshot(&reg), before, "{label}: registry differs after undoing every entry");
        assert!(journal.entries.iter().all(|e| e.reverted), "{label}: an entry was left open");
    }
}

#[test]
fn undoing_each_tweak_by_name_also_returns_to_the_baseline() {
    for (label, base) in baselines() {
        let mut reg = load(&base);
        let before = snapshot(&reg);
        let mut journal = Journal::default();
        apply(&mut reg, &mut journal, &ids(), "2026-12-22 12:00:00").unwrap();
        for id in changed_ids(&journal) {
            revert_tweak(&mut reg, &mut journal, &id).unwrap_or_else(|e| panic!("{label} {id}: {e}"));
        }
        assert_eq!(snapshot(&reg), before, "{label}: registry differs after undoing every tweak");
    }
}

/// A tweak applied twice, with an undo in between, still ends where it started.
#[test]
fn apply_undo_apply_undo_is_stable() {
    for (label, base) in baselines() {
        let mut reg = load(&base);
        let before = snapshot(&reg);
        let mut journal = Journal::default();
        for round in 0..2 {
            apply(&mut reg, &mut journal, &ids(), &format!("2026-12-22 12:0{round}:00")).unwrap();
            for id in changed_ids(&journal) {
                revert_tweak(&mut reg, &mut journal, &id).unwrap();
            }
        }
        assert_eq!(snapshot(&reg), before, "{label}");
    }
}

/// Every registry write made while applying has a journal entry whose "before" is what was really there.
#[test]
fn no_write_without_an_undo_record() {
    for (label, base) in baselines() {
        let original = load(&base);
        let mut reg = load(&base);
        let mut journal = Journal::default();
        apply(&mut reg, &mut journal, &ids(), "2026-12-22 12:00:00").unwrap();
        let recorded: std::collections::HashSet<Key> =
            journal.entries.iter().map(|e| (e.hive, e.path.to_lowercase(), e.name.to_lowercase())).collect();
        for w in &reg.writes {
            assert!(recorded.contains(w), "{label}: wrote {w:?} with no journal entry");
        }
        // The oldest entry for each value holds what the PC had before Lathe.
        for e in journal.entries.iter().rev() {
            let first_for_value = journal.entries.iter().rev().find(|x| x.hive == e.hive && x.path.eq_ignore_ascii_case(&e.path) && x.name.eq_ignore_ascii_case(&e.name)).unwrap();
            if first_for_value.id == e.id {
                let was = original.get(e.hive, &e.path, &e.name).unwrap();
                assert_eq!(e.before, was, "{label}: {} did not record the original value", e.target());
            }
        }
    }
}

/// A tweak added later is covered by these tests only if its id is unique and it has something to undo.
#[test]
fn every_definition_can_be_undone() {
    let defs = all_defs();
    let mut seen = std::collections::HashSet::new();
    for d in &defs {
        assert!(seen.insert(d.id), "duplicate id {}", d.id);
        assert!(!d.ops.is_empty(), "{} has nothing to undo", d.id);
    }
}
