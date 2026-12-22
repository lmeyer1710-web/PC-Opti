//! More tests against scanner/repairs (e968a4b). Add as crates/pcopti-core/src/repair_tests_extra.rs.
//! The first two are real tests and fail on that commit. The third is only a specification: it fails by
//! construction until the journal has a pending state, and must then be rewritten to read that state.
use crate::journal::{apply, apply_saving, revert_tweak, Journal};
use crate::registry::*;
use crate::tweaks::{find, status, TweakStatus};

const NOW: &str = "2026-12-22 12:00:00";
const DX: &str = r"Software\Microsoft\DirectX\UserGpuPreferences";
fn ids(v: &[&str]) -> Vec<String> { v.iter().map(|s| s.to_string()).collect() }

#[test]
fn undo_of_a_key_value_tweak_survives_another_pair_changing() {
    // Another tool changes a different pair in the same string after ours. Our pair can still be undone.
    let mut reg = MemoryRegistry::default();
    reg.set(Hive::Hkcu, DX, "DirectXUserGlobalSettings", &RegValue::Str("VRROptimizeEnable=0;".into())).unwrap();
    let mut j = Journal::default();
    apply(&mut reg, &mut j, &ids(&["windowed-opt"]), NOW).unwrap();
    reg.set(Hive::Hkcu, DX, "DirectXUserGlobalSettings", &RegValue::Str("VRROptimizeEnable=1;SwapEffectUpgradeEnable=1;".into())).unwrap();
    assert!(revert_tweak(&mut reg, &mut j, "windowed-opt").is_ok(), "turn off fails because an unrelated pair changed");
    assert_eq!(reg.get(Hive::Hkcu, DX, "DirectXUserGlobalSettings").unwrap(), Some(RegValue::Str("VRROptimizeEnable=1;".into())));
}

#[test]
fn undo_of_two_runs_does_not_end_in_an_error() {
    // Run 1, the user sets their own value, run 2 over it, then undo. Both must finish or say so clearly,
    // and the user's value must not be lost.
    let p = r"SYSTEM\CurrentControlSet\Control\GraphicsDrivers";
    let mut reg = MemoryRegistry::default();
    reg.set(Hive::Hklm, p, "HwSchMode", &RegValue::Dword(1)).unwrap();
    let mut j = Journal::default();
    apply(&mut reg, &mut j, &ids(&["hags"]), NOW).unwrap();
    reg.set(Hive::Hklm, p, "HwSchMode", &RegValue::Dword(0)).unwrap();
    apply(&mut reg, &mut j, &ids(&["hags"]), "2026-12-22 12:05:00").unwrap();
    let r = revert_tweak(&mut reg, &mut j, "hags");
    assert_eq!(reg.get(Hive::Hklm, p, "HwSchMode").unwrap(), Some(RegValue::Dword(0)), "the user's own value (0) is back");
    assert!(r.is_ok(), "undo ends in an error although nothing is wrong: {r:?}");
    assert!(j.entries.iter().all(|e| e.reverted), "an entry stays open for ever");
}

#[test]
fn a_crash_before_the_write_does_not_leave_a_change_that_looks_applied() {
    // The log is saved with the entry pending, then the PC dies before the write.
    let mut reg = MemoryRegistry::default();
    let mut j = Journal::default();
    let mut saved: Option<Journal> = None;
    let _ = apply_saving(&mut reg, &mut j, &ids(&["hags"]), NOW, &mut |j| {
        // Only the first save is what a crash would leave on disk.
        if saved.is_none() {
            saved = Some(Journal { entries: j.entries.clone() });
        }
        Ok(())
    });
    let mut after_crash = saved.unwrap();
    assert!(after_crash.entries[0].pending, "saved before the write, so it is marked as not yet made");
    reg.values.clear(); // the write never happened
    assert_eq!(status(&reg, &find("hags").unwrap()).unwrap(), TweakStatus::NotApplied);
    assert!(after_crash.settle(&reg).unwrap());
    assert!(after_crash.entries.is_empty(), "the change that never happened is gone from the log");
}

#[test]
fn a_crash_after_the_write_keeps_the_change_and_its_undo() {
    let mut reg = MemoryRegistry::default();
    let mut j = Journal::default();
    let mut first: Option<Journal> = None;
    apply_saving(&mut reg, &mut j, &ids(&["hags"]), NOW, &mut |j| {
        if first.is_none() {
            first = Some(Journal { entries: j.entries.clone() });
        }
        Ok(())
    })
    .unwrap();
    // The write happened but the second save did not: the disk still says pending.
    let mut after_crash = first.unwrap();
    assert!(after_crash.entries[0].pending);
    assert!(!after_crash.settle(&reg).is_err());
    assert_eq!(after_crash.entries.len(), 1);
    assert!(!after_crash.entries[0].pending, "the value is there, so the change stands");
    revert_tweak(&mut reg, &mut after_crash, "hags").unwrap();
    assert!(reg.values.is_empty());
}

#[test]
fn a_finished_run_leaves_nothing_pending() {
    let mut reg = MemoryRegistry::default();
    let mut j = Journal::default();
    apply(&mut reg, &mut j, &ids(&["mmcss"]), NOW).unwrap();
    assert!(j.entries.iter().all(|e| !e.pending));
}

#[test]
fn an_old_log_without_the_pending_field_still_loads() {
    let old = r#"{"entries":[{"id":"j1","time":"t","tweakId":"hags","hive":"Hklm","path":"p","name":"n","before":null,"after":{"type":"Dword","value":2},"reverted":false}]}"#;
    let j: Journal = serde_json::from_str(old).unwrap();
    assert!(!j.entries[0].pending);
}
