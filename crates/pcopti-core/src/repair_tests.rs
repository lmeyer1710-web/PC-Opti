//! Tests for the undo repairs (test-plan.md, faults F2 and F3). Each fails on main at 9ad2480.
//! Add as `crates/pcopti-core/src/repair_tests.rs` with `#[cfg(test)] mod repair_tests;` in lib.rs.
use crate::journal::{apply, revert_tweak, Journal};
use crate::registry::*;

const P: &str = r"SYSTEM\CurrentControlSet\Control\GraphicsDrivers";
const NOW: &str = "2026-12-22 12:00:00";

/// A registry that refuses writes, or lets only the first `allow` through.
struct Refusing { inner: MemoryRegistry, allow: usize, done: usize }
impl Registry for Refusing {
    fn get(&self, h: Hive, p: &str, n: &str) -> Result<Option<RegValue>> { self.inner.get(h, p, n) }
    fn set(&mut self, h: Hive, p: &str, n: &str, v: &RegValue) -> Result<()> {
        if self.done >= self.allow { return Err("Access denied".into()); }
        self.done += 1;
        self.inner.set(h, p, n, v)
    }
    fn delete(&mut self, h: Hive, p: &str, n: &str) -> Result<()> { self.inner.delete(h, p, n) }
}

#[test]
fn f3_a_refused_write_is_not_logged_as_made() {
    let mut reg = Refusing { inner: MemoryRegistry::default(), allow: 0, done: 0 };
    let mut j = Journal::default();
    assert!(apply(&mut reg, &mut j, &["hags".to_string()], NOW).is_err());
    assert!(j.entries.is_empty() || j.entries.iter().all(|e| e.reverted), "log lists a change that never happened");
}

#[test]
fn f2_undo_never_overwrites_a_value_changed_after_ours() {
    let mut reg = MemoryRegistry::default();
    let mut j = Journal::default();
    apply(&mut reg, &mut j, &["hags".to_string()], NOW).unwrap();
    // The user, or another program, sets their own value afterwards.
    reg.set(Hive::Hklm, P, "HwSchMode", &RegValue::Dword(1)).unwrap();
    let _ = revert_tweak(&mut reg, &mut j, "hags");
    assert_eq!(reg.get(Hive::Hklm, P, "HwSchMode").unwrap(), Some(RegValue::Dword(1)), "undo removed a value we did not write");
}

#[test]
fn f2_undo_still_works_when_nothing_changed_since() {
    let mut reg = MemoryRegistry::default();
    reg.set(Hive::Hklm, P, "HwSchMode", &RegValue::Dword(1)).unwrap();
    let mut j = Journal::default();
    apply(&mut reg, &mut j, &["hags".to_string()], NOW).unwrap();
    revert_tweak(&mut reg, &mut j, "hags").unwrap();
    assert_eq!(reg.get(Hive::Hklm, P, "HwSchMode").unwrap(), Some(RegValue::Dword(1)));
}

// ---- Repairs 1 to 4 (journal saved before each write, values keep their type)

use crate::journal::apply_saving;
use crate::watcher::{apply_session_saving, Owned};
use std::cell::RefCell;
use std::rc::Rc;

/// Remembers, at the moment of every write, what the "disk" held, and can fail the next save.
struct Spy {
    inner: MemoryRegistry,
    disk: Rc<RefCell<Vec<usize>>>,
}
impl Registry for Spy {
    fn get(&self, h: Hive, p: &str, n: &str) -> Result<Option<RegValue>> { self.inner.get(h, p, n) }
    fn set(&mut self, h: Hive, p: &str, n: &str, v: &RegValue) -> Result<()> {
        // What was on disk when this write happened: how many entries the saved journal had.
        let on_disk = *self.disk.borrow().last().unwrap_or(&0);
        assert!(on_disk > 0, "a registry write happened before any journal was saved");
        self.inner.set(h, p, n, v)
    }
    fn delete(&mut self, h: Hive, p: &str, n: &str) -> Result<()> { self.inner.delete(h, p, n) }
}

#[test]
fn r1_the_log_is_on_disk_before_every_write() {
    let disk = Rc::new(RefCell::new(Vec::new()));
    let mut reg = Spy { inner: MemoryRegistry::default(), disk: disk.clone() };
    let mut j = Journal::default();
    // "mmcss" writes four values; each write must find one more entry already saved.
    let d = disk.clone();
    let n = apply_saving(&mut reg, &mut j, &["mmcss".to_string()], NOW, &mut |j| { d.borrow_mut().push(j.entries.len()); Ok(()) }).unwrap();
    assert_eq!(n, 4);
    // Each write saves twice: pending before it, settled after it.
    assert_eq!(*disk.borrow(), vec![1, 1, 2, 2, 3, 3, 4, 4]);
}

#[test]
fn r1_when_the_log_cannot_be_saved_nothing_is_written() {
    let mut reg = MemoryRegistry::default();
    let mut j = Journal::default();
    let r = apply_saving(&mut reg, &mut j, &["hags".to_string()], NOW, &mut |_| Err("disk full".into()));
    assert!(r.unwrap_err().contains("nothing was changed"));
    assert!(reg.values.is_empty(), "the registry was written although the undo record was not");
    assert!(j.entries.is_empty());
}

#[test]
fn r1_a_refused_write_also_cleans_the_saved_log() {
    let mut reg = Refusing { inner: MemoryRegistry::default(), allow: 0, done: 0 };
    let mut j = Journal::default();
    let mut saved = Vec::new();
    assert!(apply_saving(&mut reg, &mut j, &["hags".to_string()], NOW, &mut |j| { saved.push(j.entries.len()); Ok(()) }).is_err());
    assert_eq!(saved, vec![1, 0], "saved with the entry, then saved again without it");
}

#[test]
fn r1_the_watcher_saves_its_list_with_the_log() {
    let mut reg = MemoryRegistry::default();
    let mut j = Journal::default();
    let mut owned = Owned::default();
    let mut seen: Vec<(usize, usize)> = Vec::new();
    let r = apply_session_saving(&mut reg, &mut j, &mut owned, &["dvr".to_string()], NOW, &mut |j, o| {
        seen.push((j.entries.len(), o.entries.get("dvr").map_or(0, |v| v.len())));
        Ok(())
    });
    assert_eq!(r.applied, vec!["dvr".to_string()]);
    // Two values, each saved before the write and again after it, with the log and the owned list agreeing.
    assert_eq!(seen, vec![(1, 1), (1, 1), (2, 2), (2, 2)]);
    assert_eq!(owned.entries["dvr"].len(), 2);
}

#[test]
fn r1_the_watcher_forgets_an_entry_whose_write_was_refused() {
    let mut reg = Refusing { inner: MemoryRegistry::default(), allow: 0, done: 0 };
    let mut j = Journal::default();
    let mut owned = Owned::default();
    let r = apply_session_saving(&mut reg, &mut j, &mut owned, &["dvr".to_string()], NOW, &mut |_, _| Ok(()));
    assert_eq!(r.failed.len(), 1);
    assert!(j.entries.is_empty());
    assert!(owned.is_empty());
}

#[test]
fn r3_undo_keeps_the_type_the_value_had() {
    // A value of a type no tweak writes (an expandable string) comes back as that type, not as plain text.
    let mut reg = MemoryRegistry::default();
    reg.set(Hive::Hklm, P, "HwSchMode", &RegValue::ExpandStr("%SystemRoot%\\x".into())).unwrap();
    let mut j = Journal::default();
    apply(&mut reg, &mut j, &["hags".to_string()], NOW).unwrap();
    assert_eq!(reg.get(Hive::Hklm, P, "HwSchMode").unwrap(), Some(RegValue::Dword(2)));
    revert_tweak(&mut reg, &mut j, "hags").unwrap();
    assert_eq!(reg.get(Hive::Hklm, P, "HwSchMode").unwrap(), Some(RegValue::ExpandStr("%SystemRoot%\\x".into())));
    // And every kind of value survives the log file.
    let json = serde_json::to_string(&vec![RegValue::MultiStr(vec!["a".into(), "b".into()]), RegValue::Qword(1 << 40), RegValue::Other { kind: 3, bytes: vec![1, 2] }]).unwrap();
    let back: Vec<RegValue> = serde_json::from_str(&json).unwrap();
    assert_eq!(back[1], RegValue::Qword(1 << 40));
}

#[test]
fn r2_a_damaged_log_is_an_error_not_an_empty_log() {
    let path = std::env::temp_dir().join(format!("pcopti-damaged-{}.json", std::process::id()));
    std::fs::write(&path, "{ this is not json").unwrap();
    assert!(Journal::try_load(&path).is_err());
    assert_eq!(std::fs::read_to_string(&path).unwrap(), "{ this is not json", "the damaged file was left as it is");
    std::fs::remove_file(&path).ok();
}

#[test]
fn f2_undo_after_a_crash_before_the_write_just_marks_it_done() {
    // The log was saved, the PC crashed before the write: the value is still what it was.
    let mut reg = MemoryRegistry::default();
    reg.set(Hive::Hklm, P, "HwSchMode", &RegValue::Dword(1)).unwrap();
    let mut j = Journal::default();
    apply_saving(&mut reg, &mut j, &["hags".to_string()], NOW, &mut |_| Ok(())).unwrap();
    reg.set(Hive::Hklm, P, "HwSchMode", &RegValue::Dword(1)).unwrap(); // as if the write never happened
    revert_tweak(&mut reg, &mut j, "hags").unwrap();
    assert_eq!(reg.get(Hive::Hklm, P, "HwSchMode").unwrap(), Some(RegValue::Dword(1)));
    assert!(j.entries.iter().all(|e| e.reverted));
}
