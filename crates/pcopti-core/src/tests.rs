use crate::journal::{apply, revert, revert_tweak, Journal};
use crate::parse::*;
use crate::registry::*;
use crate::tweaks::*;

const NOW: &str = "2026-12-18 17:00:00";
const HAGS: &str = r"SYSTEM\CurrentControlSet\Control\GraphicsDrivers";

fn ids(v: &[&str]) -> Vec<String> {
    v.iter().map(|s| s.to_string()).collect()
}

#[test]
fn apply_records_the_old_value_before_writing() {
    let mut reg = MemoryRegistry::default();
    reg.set(Hive::Hklm, HAGS, "HwSchMode", &RegValue::Dword(1)).unwrap();
    let mut j = Journal::default();
    assert_eq!(apply(&mut reg, &mut j, &ids(&["hags"]), NOW).unwrap(), 1);
    assert_eq!(reg.get(Hive::Hklm, HAGS, "HwSchMode").unwrap(), Some(RegValue::Dword(2)));
    assert_eq!(j.entries[0].before, Some(RegValue::Dword(1)));
    assert_eq!(j.entries[0].after, RegValue::Dword(2));
}

#[test]
fn revert_restores_the_old_value() {
    let mut reg = MemoryRegistry::default();
    reg.set(Hive::Hklm, HAGS, "HwSchMode", &RegValue::Dword(1)).unwrap();
    let mut j = Journal::default();
    apply(&mut reg, &mut j, &ids(&["hags"]), NOW).unwrap();
    let id = j.entries[0].id.clone();
    revert(&mut reg, &mut j, &id).unwrap();
    assert_eq!(reg.get(Hive::Hklm, HAGS, "HwSchMode").unwrap(), Some(RegValue::Dword(1)));
    assert!(j.entries[0].reverted);
}

#[test]
fn revert_deletes_a_value_that_did_not_exist() {
    let mut reg = MemoryRegistry::default();
    let mut j = Journal::default();
    apply(&mut reg, &mut j, &ids(&["power-throttling"]), NOW).unwrap();
    assert_eq!(j.entries[0].before, None);
    revert_tweak(&mut reg, &mut j, "power-throttling").unwrap();
    assert_eq!(reg.values.len(), 0, "the value PC-Opti created is removed again");
}

#[test]
fn values_already_at_target_are_skipped_and_not_journaled() {
    let mut reg = MemoryRegistry::default();
    reg.set(Hive::Hklm, HAGS, "HwSchMode", &RegValue::Dword(2)).unwrap();
    let mut j = Journal::default();
    assert_eq!(apply(&mut reg, &mut j, &ids(&["hags"]), NOW).unwrap(), 0);
    assert!(j.entries.is_empty());
}

#[test]
fn a_multi_value_tweak_reverts_completely() {
    let mut reg = MemoryRegistry::default();
    let mmcss = r"SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile";
    reg.set(Hive::Hklm, mmcss, "SystemResponsiveness", &RegValue::Dword(20)).unwrap();
    let mut j = Journal::default();
    assert_eq!(apply(&mut reg, &mut j, &ids(&["mmcss"]), NOW).unwrap(), 4);
    assert_eq!(status(&reg, &find("mmcss").unwrap()).unwrap(), TweakStatus::Applied);
    assert_eq!(revert_tweak(&mut reg, &mut j, "mmcss").unwrap(), 4);
    assert_eq!(status(&reg, &find("mmcss").unwrap()).unwrap(), TweakStatus::NotApplied);
    assert_eq!(reg.get(Hive::Hklm, mmcss, "SystemResponsiveness").unwrap(), Some(RegValue::Dword(20)));
    assert_eq!(reg.values.len(), 1, "only the original value remains");
}

#[test]
fn reverting_twice_changes_nothing() {
    let mut reg = MemoryRegistry::default();
    let mut j = Journal::default();
    apply(&mut reg, &mut j, &ids(&["dvr"]), NOW).unwrap();
    revert_tweak(&mut reg, &mut j, "dvr").unwrap();
    let id = j.entries[0].id.clone();
    reg.set(Hive::Hkcu, r"System\GameConfigStore", "GameDVR_Enabled", &RegValue::Dword(1)).unwrap();
    revert(&mut reg, &mut j, &id).unwrap();
    assert_eq!(reg.get(Hive::Hkcu, r"System\GameConfigStore", "GameDVR_Enabled").unwrap(), Some(RegValue::Dword(1)), "a reverted entry is not applied again");
}

#[test]
fn a_failure_midway_leaves_earlier_writes_revertable() {
    let mut reg = MemoryRegistry::default();
    let mut j = Journal::default();
    assert!(apply(&mut reg, &mut j, &ids(&["hags", "no-such-tweak"]), NOW).is_err());
    // hags was written and journaled before the failure, so it can still be undone
    assert_eq!(j.entries.len(), 1);
    revert_tweak(&mut reg, &mut j, "hags").unwrap();
    assert!(reg.values.is_empty());
}

#[test]
fn preview_matches_what_apply_writes() {
    let mut reg = MemoryRegistry::default();
    reg.set(Hive::Hkcu, r"Software\Microsoft\Windows\CurrentVersion\Themes\Personalize", "EnableTransparency", &RegValue::Dword(1)).unwrap();
    let p = preview(&reg, &find("transparency").unwrap()).unwrap();
    assert_eq!(p[0].from, "1");
    assert_eq!(p[0].to, "0");
    assert!(p[0].target.starts_with("HKCU\\Software"));
}

#[test]
fn every_tweak_id_is_unique_and_has_ops() {
    let defs = tweak_defs();
    let mut seen = std::collections::HashSet::new();
    for d in &defs {
        assert!(seen.insert(d.id), "duplicate {}", d.id);
        assert!(!d.ops.is_empty());
    }
}

#[test]
fn journal_survives_a_save_and_load() {
    let mut reg = MemoryRegistry::default();
    let mut j = Journal::default();
    apply(&mut reg, &mut j, &ids(&["net-throttle"]), NOW).unwrap();
    let path = std::env::temp_dir().join(format!("pcopti-test-{}.json", std::process::id()));
    j.save(&path).unwrap();
    let back = Journal::load(&path);
    std::fs::remove_file(&path).ok();
    assert_eq!(back.entries, j.entries);
    assert_eq!(back.entries[0].after.to_string(), "0xFFFFFFFF");
}

#[test]
fn parsers() {
    assert_eq!(wmi_time("20261218120000.000000-300").as_deref(), Some("2026-12-18 12:00:00"));
    assert_eq!(wmi_time("garbage"), None);
    assert_eq!(memory_type(34), "DDR5");
    assert_eq!(power_plan("Power Scheme GUID: 381b4222-f694-41f0-9685-ff5bb260df2e  (Balanced)").as_deref(), Some("Balanced"));
    assert_eq!(windows_name("Windows 10 Pro", "24H2", 26100), "Windows 11 Pro 24H2");
    assert_eq!(windows_name("Windows 10 Pro", "22H2", 19045), "Windows 10 Pro 22H2");
    assert_eq!(gpu_driver_version(true, "32.0.15.6094"), "560.94");
    assert_eq!(gpu_driver_version(true, "31.0.15.5123"), "551.23");
    assert_eq!(gpu_driver_version(false, "32.0.21013.1000"), "32.0.21013.1000");
    assert_eq!(days_between("2026-12-06", "2026-12-18"), Some(12));
    assert_eq!(days_between("2025-12-18", "2026-12-18"), Some(365));
}

#[test]
fn key_value_strings_change_one_pair_and_keep_the_rest() {
    use crate::tweaks::set_kv;
    assert_eq!(set_kv("", "SwapEffectUpgradeEnable", "1"), "SwapEffectUpgradeEnable=1;");
    assert_eq!(set_kv("VRROptimizeEnable=0;SwapEffectUpgradeEnable=0;", "SwapEffectUpgradeEnable", "1"), "VRROptimizeEnable=0;SwapEffectUpgradeEnable=1;");
    assert_eq!(set_kv("AutoHDREnable=1;", "SwapEffectUpgradeEnable", "1"), "AutoHDREnable=1;SwapEffectUpgradeEnable=1;");
}

#[test]
fn windowed_optimizations_keep_other_directx_settings_and_revert_exactly() {
    use crate::registry::{Hive, RegValue, Registry};
    let mut reg = MemoryRegistry::default();
    let path = r"Software\Microsoft\DirectX\UserGpuPreferences";
    reg.set(Hive::Hkcu, path, "DirectXUserGlobalSettings", &RegValue::Str("VRROptimizeEnable=0;".into())).unwrap();
    let mut j = Journal::default();
    assert_eq!(apply(&mut reg, &mut j, &ids(&["windowed-opt"]), "2026-12-20 20:00:00").unwrap(), 1);
    assert_eq!(reg.get(Hive::Hkcu, path, "DirectXUserGlobalSettings").unwrap(), Some(RegValue::Str("VRROptimizeEnable=0;SwapEffectUpgradeEnable=1;".into())));
    assert_eq!(status(&reg, &find("windowed-opt").unwrap()).unwrap(), TweakStatus::Applied);
    revert_tweak(&mut reg, &mut j, "windowed-opt").unwrap();
    assert_eq!(reg.get(Hive::Hkcu, path, "DirectXUserGlobalSettings").unwrap(), Some(RegValue::Str("VRROptimizeEnable=0;".into())));
}

#[test]
fn x3d_layouts() {
    use crate::parse::{vcache, VCache};
    assert_eq!(vcache("AMD Ryzen 7 7800X3D 8-Core Processor"), VCache::SingleDie);
    assert_eq!(vcache("AMD Ryzen 7 9800X3D 8-Core Processor"), VCache::SingleDie);
    assert_eq!(vcache("AMD Ryzen 9 7950X3D 16-Core Processor"), VCache::DualDie);
    assert_eq!(vcache("AMD Ryzen 9 9900X3D 12-Core Processor"), VCache::DualDie);
    assert_eq!(vcache("AMD Ryzen 9 9950X3D2 16-Core Processor"), VCache::DualDie);
    assert_eq!(vcache("AMD Ryzen 7 7700X 8-Core Processor"), VCache::None);
}

#[test]
fn turn_off_with_no_log_changes_nothing_and_offers_a_reset_only_where_the_default_is_known() {
    use crate::journal::{reset_to_default, unlogged};
    let mut reg = MemoryRegistry::default();
    let mut j = Journal::default();
    // Applied with one journal, then the log is lost ("reinstall"), or the value was set before Lathe came.
    apply(&mut reg, &mut j, &ids(&["windowed-opt", "dvr"]), "2026-12-20 20:00:00").unwrap();
    reg.set(Hive::Hkcu, r"Software\Microsoft\DirectX\UserGpuPreferences", "DirectXUserGlobalSettings", &RegValue::Str("VRROptimizeEnable=1;SwapEffectUpgradeEnable=1;".into())).unwrap();
    let mut fresh = Journal::default();
    let snapshot = |r: &MemoryRegistry| {
        let mut v: Vec<_> = r.values.iter().map(|(k, v)| format!("{k:?}={v:?}")).collect();
        v.sort();
        v
    };
    let before = snapshot(&reg);
    // Turn off does nothing: Lathe did not set these, so there is nothing to undo.
    assert_eq!(revert_tweak(&mut reg, &mut fresh, "windowed-opt").unwrap(), 0);
    assert_eq!(revert_tweak(&mut reg, &mut fresh, "dvr").unwrap(), 0);
    assert_eq!(snapshot(&reg), before);
    assert!(fresh.entries.is_empty());
    // The current value is shown. No default is known for the DirectX string, so nothing is offered for it.
    let u = unlogged(&reg, &fresh, "windowed-opt").unwrap();
    assert_eq!(u.len(), 1);
    assert!(u[0].current.contains("SwapEffectUpgradeEnable=1") && u[0].default.is_none());
    assert_eq!(reset_to_default(&mut reg, &mut fresh, "windowed-opt", "2026-12-22 12:00:00", &mut |_| Ok(())).unwrap(), 0);
    assert_eq!(snapshot(&reg), before);
    // Game DVR has a known default: it is listed with that default, and the reset is journaled and undoable.
    let u = unlogged(&reg, &fresh, "dvr").unwrap();
    assert_eq!(u.len(), 2);
    assert!(u.iter().all(|i| i.default.as_deref() == Some("1") && i.current == "0"));
    assert_eq!(reset_to_default(&mut reg, &mut fresh, "dvr", "2026-12-22 12:00:00", &mut |_| Ok(())).unwrap(), 2);
    assert_eq!(reg.get(Hive::Hkcu, r"System\GameConfigStore", "GameDVR_Enabled").unwrap(), Some(RegValue::Dword(1)));
    assert_eq!(fresh.entries.len(), 2);
    assert!(fresh.entries.iter().all(|e| e.before == Some(RegValue::Dword(0)) && !e.reverted));
    // Its own undo record puts back exactly what was there.
    assert_eq!(revert_tweak(&mut reg, &mut fresh, "dvr").unwrap(), 2);
    assert_eq!(reg.get(Hive::Hkcu, r"System\GameConfigStore", "GameDVR_Enabled").unwrap(), Some(RegValue::Dword(0)));
    // A tweak Lathe did log is not "unlogged".
    let mut j2 = Journal::default();
    let mut reg2 = MemoryRegistry::default();
    apply(&mut reg2, &mut j2, &ids(&["dvr"]), "2026-12-20 20:00:00").unwrap();
    assert!(unlogged(&reg2, &j2, "dvr").unwrap().is_empty());
}

/// A registry whose writes fail, to stand in for a crash or refusal right after the undo record was saved.
struct FailingSet(MemoryRegistry);
impl Registry for FailingSet {
    fn get(&self, h: Hive, p: &str, n: &str) -> Result<Option<RegValue>> {
        self.0.get(h, p, n)
    }
    fn set(&mut self, _: Hive, _: &str, _: &str, _: &RegValue) -> Result<()> {
        Err("refused".into())
    }
    fn delete(&mut self, h: Hive, p: &str, n: &str) -> Result<()> {
        self.0.delete(h, p, n)
    }
}

#[test]
fn a_reset_is_in_the_log_on_disk_before_the_registry_changes() {
    use crate::journal::reset_to_default;
    let mut reg = MemoryRegistry::default();
    let mut j = Journal::default();
    apply(&mut reg, &mut j, &ids(&["dvr"]), "2026-12-20 20:00:00").unwrap();
    let key = (Hive::Hkcu, r"System\GameConfigStore".to_string(), "GameDVR_Enabled".to_string());
    // What was saved at each save, and what the registry held at that moment.
    let mut saves: Vec<(bool, Option<RegValue>)> = Vec::new();
    let mut fresh = Journal::default();
    let held = reg.values.get(&key).cloned();
    let n = reset_to_default(&mut reg, &mut fresh, "dvr", "2026-12-22 12:00:00", &mut |jr| {
        saves.push((jr.entries.first().is_some_and(|e| e.pending), held.clone()));
        Ok(())
    })
    .unwrap();
    assert_eq!(n, 2);
    // The first save held a pending entry while the value still had the old setting (0).
    assert_eq!(saves[0], (true, Some(RegValue::Dword(0))));
    assert!(fresh.entries.iter().all(|e| !e.pending && !e.reverted));
    // A log that cannot be saved stops the reset before anything is written.
    let mut reg2 = MemoryRegistry::default();
    let mut j2 = Journal::default();
    apply(&mut reg2, &mut j2, &ids(&["dvr"]), "2026-12-20 20:00:00").unwrap();
    let mut fresh2 = Journal::default();
    let e = reset_to_default(&mut reg2, &mut fresh2, "dvr", "2026-12-22 12:00:00", &mut |_| Err("disk full".into())).unwrap_err();
    assert!(e.contains("nothing was changed"));
    assert_eq!(reg2.get(Hive::Hkcu, r"System\GameConfigStore", "GameDVR_Enabled").unwrap(), Some(RegValue::Dword(0)));
    assert!(fresh2.entries.is_empty());
    // A refused write: the pending record was saved first, then removed again, and the log is saved without it.
    let mut inner = MemoryRegistry::default();
    let mut j3 = Journal::default();
    apply(&mut inner, &mut j3, &ids(&["dvr"]), "2026-12-20 20:00:00").unwrap();
    let mut failing = FailingSet(inner);
    let mut fresh3 = Journal::default();
    let mut saved_lens: Vec<(usize, bool)> = Vec::new();
    let e = reset_to_default(&mut failing, &mut fresh3, "dvr", "2026-12-22 12:00:00", &mut |jr| {
        saved_lens.push((jr.entries.len(), jr.entries.first().is_some_and(|e| e.pending)));
        Ok(())
    })
    .unwrap_err();
    assert_eq!(e, "refused");
    assert_eq!(saved_lens, vec![(1, true), (0, false)], "pending record saved before the write, cleaned up after the refusal");
}
