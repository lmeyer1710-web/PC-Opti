//! Windows refuses a second restore point within 24 hours, silently. To make one before a change, PC-Opti sets
//! `SystemRestorePointCreationFrequency` to 0 for the length of the call and then puts the old value back.
//!
//! If the app or PowerShell is killed in between, the value would stay at 0 for good. So the old value is written
//! to a small marker file *before* anything changes, and `put_back` (also run at every start) restores from it.
//! The marker is only ever created, never replaced while it exists: a second `lift` after a crash must not record
//! the 0 as the "old" value.

use crate::registry::{Hive, RegValue, Registry};
use serde::{Deserialize, Serialize};
use std::path::Path;

pub const KEY: &str = r"SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore";
pub const NAME: &str = "SystemRestorePointCreationFrequency";

#[derive(Serialize, Deserialize)]
struct Marker {
    /// The value before PC-Opti touched it; `None` means it was not set.
    old: Option<u32>,
}

/// Records the current value, then sets the frequency to 0. Does nothing to the registry if it cannot record.
pub fn lift(reg: &mut dyn Registry, marker: &Path) -> Result<(), String> {
    if !marker.exists() {
        let old = match reg.get(Hive::Hklm, KEY, NAME)? {
            None => None,
            Some(RegValue::Dword(n)) => Some(n),
            // Some other type: putting it back exactly is not possible, so do not touch it.
            Some(_) => return Err("The restore point setting has an unexpected type, so PC-Opti left it alone.".into()),
        };
        write_marker(marker, &Marker { old })?;
    }
    reg.set(Hive::Hklm, KEY, NAME, &RegValue::Dword(0))
}

/// Puts the recorded value back and removes the marker, but only while the value is still the 0 that `lift` set.
/// If something else changed it since (the person, or another tool), that change is theirs and is left alone. A
/// damaged marker cannot say what the old value was: if the value is still 0 it is deleted, which is Windows'
/// default, and the marker is removed either way so this does not repeat at every start. Without a marker there is
/// nothing to do. If the registry cannot be written the marker stays, so the next start tries again.
pub fn put_back(reg: &mut dyn Registry, marker: &Path) -> Result<(), String> {
    if !marker.exists() {
        return Ok(());
    }
    let still_lifted = reg.get(Hive::Hklm, KEY, NAME)? == Some(RegValue::Dword(0));
    let old = std::fs::read_to_string(marker).ok().and_then(|t| serde_json::from_str::<Marker>(&t).ok()).map(|m| m.old);
    if still_lifted {
        match old {
            Some(Some(n)) => reg.set(Hive::Hklm, KEY, NAME, &RegValue::Dword(n))?,
            // Not set before, or the marker is damaged: back to not set.
            Some(None) | None => reg.delete(Hive::Hklm, KEY, NAME)?,
        }
    }
    std::fs::remove_file(marker).map_err(|e| format!("Could not remove the restore point marker: {e}"))
}

fn write_marker(path: &Path, m: &Marker) -> Result<(), String> {
    if let Some(dir) = path.parent() {
        std::fs::create_dir_all(dir).map_err(|e| e.to_string())?;
    }
    // Written beside it and renamed, so a half-written marker is never read.
    let tmp = path.with_extension("tmp");
    std::fs::write(&tmp, serde_json::to_string(m).map_err(|e| e.to_string())?).map_err(|e| format!("Could not record the old restore point setting: {e}"))?;
    std::fs::rename(&tmp, path).map_err(|e| e.to_string())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::registry::MemoryRegistry;

    fn marker(name: &str) -> std::path::PathBuf {
        let dir = std::env::temp_dir().join(format!("pcopti-rf-{}-{name}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        dir.join("restore-frequency.json")
    }

    fn val(r: &MemoryRegistry) -> Option<RegValue> {
        r.get(Hive::Hklm, KEY, NAME).unwrap()
    }

    #[test]
    fn lift_then_put_back_restores_the_old_value() {
        let (m, mut r) = (marker("a"), MemoryRegistry::default());
        r.set(Hive::Hklm, KEY, NAME, &RegValue::Dword(1440)).unwrap();
        lift(&mut r, &m).unwrap();
        assert_eq!(val(&r), Some(RegValue::Dword(0)));
        put_back(&mut r, &m).unwrap();
        assert_eq!(val(&r), Some(RegValue::Dword(1440)));
        assert!(!m.exists());
    }

    #[test]
    fn a_value_that_was_not_set_is_removed_again() {
        let (m, mut r) = (marker("b"), MemoryRegistry::default());
        lift(&mut r, &m).unwrap();
        put_back(&mut r, &m).unwrap();
        assert_eq!(val(&r), None);
    }

    #[test]
    fn a_killed_process_is_repaired_at_the_next_start() {
        let (m, mut r) = (marker("c"), MemoryRegistry::default());
        r.set(Hive::Hklm, KEY, NAME, &RegValue::Dword(60)).unwrap();
        lift(&mut r, &m).unwrap();
        // The process dies here: put_back never ran. The next start calls it with nothing else known.
        put_back(&mut r, &m).unwrap();
        assert_eq!(val(&r), Some(RegValue::Dword(60)));
    }

    #[test]
    fn a_second_lift_after_a_crash_does_not_record_the_zero() {
        let (m, mut r) = (marker("d"), MemoryRegistry::default());
        r.set(Hive::Hklm, KEY, NAME, &RegValue::Dword(60)).unwrap();
        lift(&mut r, &m).unwrap();
        lift(&mut r, &m).unwrap();
        put_back(&mut r, &m).unwrap();
        assert_eq!(val(&r), Some(RegValue::Dword(60)));
    }

    #[test]
    fn no_marker_means_nothing_is_touched() {
        let (m, mut r) = (marker("e"), MemoryRegistry::default());
        r.set(Hive::Hklm, KEY, NAME, &RegValue::Dword(0)).unwrap();
        put_back(&mut r, &m).unwrap();
        assert_eq!(val(&r), Some(RegValue::Dword(0)), "a 0 someone else set is not ours to change");
    }

    #[test]
    fn an_unexpected_type_is_left_alone_and_nothing_is_recorded() {
        let (m, mut r) = (marker("f"), MemoryRegistry::default());
        r.set(Hive::Hklm, KEY, NAME, &RegValue::Str("x".into())).unwrap();
        assert!(lift(&mut r, &m).is_err());
        assert_eq!(val(&r), Some(RegValue::Str("x".into())));
        assert!(!m.exists());
    }

    fn damaged(name: &str, value: Option<u32>) -> (std::path::PathBuf, MemoryRegistry) {
        let (m, mut r) = (marker(name), MemoryRegistry::default());
        if let Some(v) = value {
            r.set(Hive::Hklm, KEY, NAME, &RegValue::Dword(v)).unwrap();
        }
        std::fs::create_dir_all(m.parent().unwrap()).unwrap();
        std::fs::write(&m, "{").unwrap();
        (m, r)
    }

    #[test]
    fn a_damaged_marker_does_not_leave_zero_and_does_not_repeat() {
        let (m, mut r) = damaged("g", Some(0));
        put_back(&mut r, &m).unwrap();
        assert_eq!(val(&r), None, "back to Windows' default");
        assert!(!m.exists());
    }

    #[test]
    fn a_damaged_marker_leaves_a_changed_value_alone() {
        let (m, mut r) = damaged("h", Some(60));
        put_back(&mut r, &m).unwrap();
        assert_eq!(val(&r), Some(RegValue::Dword(60)));
        assert!(!m.exists());
    }

    #[test]
    fn a_value_changed_after_a_kill_is_not_overwritten() {
        let (m, mut r) = (marker("u"), MemoryRegistry::default());
        r.set(Hive::Hklm, KEY, NAME, &RegValue::Dword(1440)).unwrap();
        lift(&mut r, &m).unwrap();
        r.set(Hive::Hklm, KEY, NAME, &RegValue::Dword(60)).unwrap();
        put_back(&mut r, &m).unwrap();
        assert_eq!(val(&r), Some(RegValue::Dword(60)));
        assert!(!m.exists());
    }
}
