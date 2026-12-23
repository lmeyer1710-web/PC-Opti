//! "Start Lathe with Windows": one value in the current user's Run key, off by default.
//!
//! It is written only when the person switches it on, and only for this user (HKCU, so no admin). It goes through
//! the change log like every other registry change, so it can be undone from there, and Windows lists it in its own
//! startup list (Task Manager, Settings > Apps > Startup) and in Lathe's startup screen, where it can be switched
//! off the same way as any other entry. Switching it off here removes only what Lathe wrote: a Run value of the same
//! name that Lathe has no record of is left alone and the person is told.

use crate::journal::{revert_tweak, write_logged, Journal};
use crate::registry::{Hive, RegValue, Registry};

/// The log id of this setting.
pub const TWEAK_ID: &str = "start-with-windows";
pub const RUN_PATH: &str = r"Software\Microsoft\Windows\CurrentVersion\Run";
pub const RUN_NAME: &str = "Lathe";

/// The command Windows runs at sign-in: the full path of this program in quotes (so a space in the path is safe).
/// A path that is not a full Windows file path, or that holds a quote or a line break, is refused.
pub fn command_line(exe: &str) -> Result<String, String> {
    let b = exe.as_bytes();
    let full = b.len() > 3 && b[0].is_ascii_alphabetic() && b[1] == b':' && b[2] == b'\\';
    if !full || exe.chars().any(|c| c == '"' || c.is_control()) || !exe.to_lowercase().ends_with(".exe") {
        return Err("Lathe could not work out where it is installed, so it was not added to Windows startup.".into());
    }
    Ok(format!("\"{exe}\""))
}

/// Whether a log entry is exactly Lathe's own Run entry. The log file can be edited by the user, so undo only
/// writes to this one value, and only when the entry has the shape this module writes.
pub fn owns(e: &crate::journal::JournalEntry) -> bool {
    let quoted_exe = |v: &RegValue| matches!(v, RegValue::Str(s) if s.len() > 2 && s.starts_with('"') && s.to_lowercase().ends_with(".exe\"") && !s[1..s.len() - 1].contains('"'));
    e.tweak_id == TWEAK_ID
        && e.hive == Hive::Hkcu
        && e.path.eq_ignore_ascii_case(RUN_PATH)
        && e.name.eq_ignore_ascii_case(RUN_NAME)
        && quoted_exe(&e.after)
        && e.before.as_ref().map_or(true, |b| matches!(b, RegValue::Str(_) | RegValue::ExpandStr(_)))
}

/// What the startup switch shows.
#[derive(Clone, Debug, PartialEq, Eq, serde::Serialize)]
#[serde(rename_all = "camelCase")]
pub struct State {
    /// A Run value named Lathe exists.
    pub on: bool,
    /// Lathe put it there (the log has an open entry), so switching off here undoes it.
    pub set_by_lathe: bool,
}

pub fn state(reg: &dyn Registry, journal: &Journal) -> Result<State, String> {
    let on = reg.get(Hive::Hkcu, RUN_PATH, RUN_NAME)?.is_some();
    Ok(State { on, set_by_lathe: journal.entries.iter().any(|e| e.tweak_id == TWEAK_ID && !e.reverted) })
}

/// Switches it on or off. On: writes the Run value (logged first, then written); nothing changes when it already
/// holds this command. Off: undoes Lathe's own entries; when there are none, nothing is deleted and the answer says why.
pub fn set(reg: &mut dyn Registry, journal: &mut Journal, enable: bool, exe: &str, now: &str, save: &mut dyn FnMut(&Journal) -> Result<(), String>) -> Result<String, String> {
    if enable {
        let cmd = command_line(exe)?;
        let before = reg.get(Hive::Hkcu, RUN_PATH, RUN_NAME)?;
        let wrote = write_logged(reg, journal, TWEAK_ID, Hive::Hkcu, RUN_PATH, RUN_NAME, before, RegValue::Str(cmd), now, save)?;
        return Ok(if wrote { "Lathe will start when you sign in to Windows.".into() } else { "Lathe was already set to start with Windows.".into() });
    }
    if revert_tweak(reg, journal, TWEAK_ID)? > 0 {
        return Ok("Lathe will no longer start with Windows.".into());
    }
    if reg.get(Hive::Hkcu, RUN_PATH, RUN_NAME)?.is_some() {
        return Ok("A startup entry named Lathe exists, but Lathe did not add it, so it was left alone. You can switch it off in Task Manager > Startup apps.".into());
    }
    Ok("Lathe is not set to start with Windows.".into())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::registry::MemoryRegistry;

    const EXE: &str = r"C:\Program Files\Lathe\lathe.exe";

    fn run(reg: &mut MemoryRegistry, j: &mut Journal, enable: bool) -> Result<String, String> {
        set(reg, j, enable, EXE, "2026-12-23 08:00:00", &mut |_| Ok(()))
    }

    #[test]
    fn it_is_off_until_switched_on_and_writes_one_quoted_value_for_this_user() {
        let mut reg = MemoryRegistry::default();
        let mut j = Journal::default();
        assert_eq!(state(&reg, &j).unwrap(), State { on: false, set_by_lathe: false });
        run(&mut reg, &mut j, true).unwrap();
        assert_eq!(reg.get(Hive::Hkcu, RUN_PATH, RUN_NAME).unwrap(), Some(RegValue::Str(format!("\"{EXE}\""))));
        assert_eq!(reg.values.len(), 1, "nothing else is written");
        assert_eq!(state(&reg, &j).unwrap(), State { on: true, set_by_lathe: true });
    }

    #[test]
    fn switching_off_undoes_what_lathe_wrote_and_switching_on_twice_logs_once() {
        let mut reg = MemoryRegistry::default();
        let mut j = Journal::default();
        run(&mut reg, &mut j, true).unwrap();
        run(&mut reg, &mut j, true).unwrap();
        assert_eq!(j.entries.len(), 1);
        run(&mut reg, &mut j, false).unwrap();
        assert_eq!(reg.get(Hive::Hkcu, RUN_PATH, RUN_NAME).unwrap(), None);
        assert_eq!(state(&reg, &j).unwrap(), State { on: false, set_by_lathe: false });
    }

    #[test]
    fn an_entry_lathe_did_not_write_is_left_alone() {
        let mut reg = MemoryRegistry::default();
        let mut j = Journal::default();
        reg.set(Hive::Hkcu, RUN_PATH, RUN_NAME, &RegValue::Str("other.exe".into())).unwrap();
        let msg = run(&mut reg, &mut j, false).unwrap();
        assert!(msg.contains("did not add it"));
        assert_eq!(reg.get(Hive::Hkcu, RUN_PATH, RUN_NAME).unwrap(), Some(RegValue::Str("other.exe".into())));
        assert_eq!(state(&reg, &j).unwrap(), State { on: true, set_by_lathe: false });
    }

    #[test]
    fn undo_refuses_an_edited_log_entry_that_points_elsewhere() {
        let mut reg = MemoryRegistry::default();
        let mut j = Journal::default();
        run(&mut reg, &mut j, true).unwrap();
        // A hand-edited log must not make undo write somewhere else or put something else in the Run key.
        j.entries[0].name = "Other".into();
        reg.set(Hive::Hkcu, RUN_PATH, "Other", &RegValue::Str("x".into())).unwrap();
        assert!(run(&mut reg, &mut j, false).is_err());
        assert_eq!(reg.get(Hive::Hkcu, RUN_PATH, "Other").unwrap(), Some(RegValue::Str("x".into())));
        let mut j2 = Journal::default();
        let mut reg2 = MemoryRegistry::default();
        run(&mut reg2, &mut j2, true).unwrap();
        j2.entries[0].after = RegValue::Str("cmd /c evil".into());
        reg2.set(Hive::Hkcu, RUN_PATH, RUN_NAME, &RegValue::Str("cmd /c evil".into())).unwrap();
        assert!(run(&mut reg2, &mut j2, false).is_err());
    }

    #[test]
    fn a_failed_log_save_writes_nothing() {
        let mut reg = MemoryRegistry::default();
        let mut j = Journal::default();
        let r = set(&mut reg, &mut j, true, EXE, "2026-12-23 08:00:00", &mut |_| Err("disk full".into()));
        assert!(r.unwrap_err().contains("nothing was changed"));
        assert!(reg.values.is_empty() && j.entries.is_empty());
    }

    #[test]
    fn only_a_full_exe_path_without_quotes_is_accepted() {
        assert_eq!(command_line(EXE).unwrap(), format!("\"{EXE}\""));
        for bad in ["", "lathe.exe", r"\\server\share\lathe.exe", "C:\\a\"b.exe", "C:\\a\nb.exe", r"C:\a\b.dll", "C:\\"] {
            assert!(command_line(bad).is_err(), "{bad:?}");
        }
        let mut reg = MemoryRegistry::default();
        let mut j = Journal::default();
        assert!(set(&mut reg, &mut j, true, "lathe.exe", "t", &mut |_| Ok(())).is_err());
        assert!(reg.values.is_empty());
    }
}
