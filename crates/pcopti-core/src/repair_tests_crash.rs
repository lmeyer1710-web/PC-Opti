//! Crash tests for scanner/repairs (4d25501). Add as crates/pcopti-core/src/repair_tests_crash.rs.
use crate::journal::{apply_saving, revert_tweak, Journal};
use crate::registry::*;
use crate::tweaks::{find, status, TweakStatus};

const NOW: &str = "2026-12-22 12:00:00";
const MM: &str = r"SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile";

/// Stops the "PC" after `n` writes: the write itself happens, then every later call fails and the
/// last saved journal is what survives on disk.
struct DiesAfter { inner: MemoryRegistry, n: usize, done: usize }
impl Registry for DiesAfter {
    fn get(&self, h: Hive, p: &str, k: &str) -> Result<Option<RegValue>> { self.inner.get(h, p, k) }
    fn set(&mut self, h: Hive, p: &str, k: &str, v: &RegValue) -> Result<()> {
        if self.done >= self.n { return Err("power lost".into()); }
        self.done += 1;
        self.inner.set(h, p, k, v)
    }
    fn delete(&mut self, h: Hive, p: &str, k: &str) -> Result<()> { self.inner.delete(h, p, k) }
}

fn crash_during_mmcss(after_writes: usize) -> (Journal, MemoryRegistry) {
    let mut reg = DiesAfter { inner: MemoryRegistry::default(), n: after_writes, done: 0 };
    reg.inner.set(Hive::Hklm, MM, "SystemResponsiveness", &RegValue::Dword(20)).unwrap();
    let mut j = Journal::default();
    let mut on_disk = Journal::default();
    let _ = apply_saving(&mut reg, &mut j, &["mmcss".to_string()], NOW, &mut |j| { on_disk = Journal { entries: j.entries.clone() }; Ok(()) });
    // After the "crash" only the last saved journal and the registry exist.
    (on_disk, reg.inner)
}

#[test]
fn a_crash_in_the_middle_of_a_four_value_tweak_leaves_a_log_that_undoes_cleanly() {
    for writes in 0..=3 {
        let (mut disk, mut reg) = crash_during_mmcss(writes);
        disk.settle(&reg).unwrap();
        revert_tweak(&mut reg, &mut disk, "mmcss").unwrap_or_else(|e| panic!("after {writes} writes: {e}"));
        assert_eq!(reg.get(Hive::Hklm, MM, "SystemResponsiveness").unwrap(), Some(RegValue::Dword(20)), "after {writes} writes");
        assert_eq!(reg.values.len(), 1, "after {writes} writes: something we wrote is still there");
        assert_eq!(status(&reg, &find("mmcss").unwrap()).unwrap(), TweakStatus::NotApplied);
    }
}

#[test]
fn a_log_from_v0_6_1_without_the_pending_field_still_loads_and_undoes() {
    let json = r#"{"entries":[{"id":"j1","time":"t","tweakId":"hags","hive":"Hklm","path":"SYSTEM\\CurrentControlSet\\Control\\GraphicsDrivers","name":"HwSchMode","before":null,"after":{"type":"Dword","value":2},"reverted":false}]}"#;
    let mut j: Journal = serde_json::from_str(json).expect("old log must load");
    assert!(!j.entries[0].pending);
    let mut reg = MemoryRegistry::default();
    reg.set(Hive::Hklm, r"SYSTEM\CurrentControlSet\Control\GraphicsDrivers", "HwSchMode", &RegValue::Dword(2)).unwrap();
    revert_tweak(&mut reg, &mut j, "hags").unwrap();
    assert!(reg.values.is_empty());
}

/// A registry where one value cannot be read.
struct Unreadable { inner: MemoryRegistry, bad: &'static str }
impl Registry for Unreadable {
    fn get(&self, h: Hive, p: &str, k: &str) -> Result<Option<RegValue>> { if k == self.bad { Err("access denied".into()) } else { self.inner.get(h, p, k) } }
    fn set(&mut self, h: Hive, p: &str, k: &str, v: &RegValue) -> Result<()> { self.inner.set(h, p, k, v) }
    fn delete(&mut self, h: Hive, p: &str, k: &str) -> Result<()> { self.inner.delete(h, p, k) }
}

#[test]
fn one_unreadable_pending_value_does_not_block_the_rest() {
    // All four values were written, but two entries were left marked pending, one of them unreadable.
    let mut inner = MemoryRegistry::default();
    let mut disk = Journal::default();
    apply_saving(&mut inner, &mut disk, &["mmcss".to_string()], NOW, &mut |_| Ok(())).unwrap();
    for e in disk.entries.iter_mut().filter(|e| e.name == "GPU Priority" || e.name == "Priority") {
        e.pending = true;
    }
    let reg = Unreadable { inner, bad: "GPU Priority" };
    assert!(disk.settle(&reg).is_ok(), "an unreadable value must not make settle fail");
    let still: Vec<&str> = disk.entries.iter().filter(|e| e.pending).map(|e| e.name.as_str()).collect();
    assert_eq!(still, vec!["GPU Priority"], "only the unreadable one stays pending");
    assert_eq!(disk.entries.len(), 4, "nothing was dropped that was actually written");
}
