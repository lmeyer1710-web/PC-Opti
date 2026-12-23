//! Programs that start with Windows: what is listed and whether Windows lets each one run.
//!
//! Read-only. Nothing here touches the registry; `pcopti-win::startup` reads it and hands
//! the raw pieces to these functions, so the rules are tested on any system.
//!
//! Windows keeps the list in the Run keys (and the two Startup folders). Whether an entry
//! is switched off in Task Manager is kept apart, in a binary value of the same name under
//! `Explorer\StartupApproved\{Run, Run32, StartupFolder}`: first byte 02 or 06 means on,
//! 03 or 07 means off, and no value means on. Sources: Harlan Carvey's note on
//! "Does Autostart really mean autostart?" (windowsir.blogspot.com, 2022-07) and the
//! "keep Windows' startup-approval flag in step" write-up in haxllo/nex PR 452. Neither is
//! Microsoft documentation, so an unexpected first byte is reported as unknown, not guessed.
//!
//! Task Manager's High/Medium/Low "startup impact" is measured at boot by Windows and is
//! not stored anywhere we can read, so this module never invents one.

use serde::Serialize;

/// Where an entry was found.
#[derive(Serialize, Clone, Copy, Debug, PartialEq, Eq)]
#[serde(rename_all = "kebab-case")]
pub enum Source {
    /// HKCU Run: starts when this user signs in.
    RunUser,
    /// HKLM Run (64-bit view): starts for every user.
    RunMachine,
    /// HKLM Wow6432Node Run: a 32-bit program, every user.
    RunMachine32,
    /// This user's Startup folder.
    FolderUser,
    /// The Startup folder shared by all users.
    FolderCommon,
}

impl Source {
    /// The StartupApproved sub-key that holds this source's on/off flags.
    pub fn approved_key(self) -> &'static str {
        match self {
            Source::RunUser | Source::RunMachine => "Run",
            Source::RunMachine32 => "Run32",
            Source::FolderUser | Source::FolderCommon => "StartupFolder",
        }
    }
    /// Short stable name used in ids.
    pub fn key(self) -> &'static str {
        match self {
            Source::RunUser => "run-user",
            Source::RunMachine => "run-machine",
            Source::RunMachine32 => "run-machine32",
            Source::FolderUser => "folder-user",
            Source::FolderCommon => "folder-common",
        }
    }
    /// Plain words for the screen.
    pub fn label(self) -> &'static str {
        match self {
            Source::RunUser => "Starts when you sign in",
            Source::RunMachine | Source::RunMachine32 => "Starts for every user",
            Source::FolderUser => "Your Startup folder",
            Source::FolderCommon => "Startup folder for all users",
        }
    }
    /// Whether a change here needs administrator rights.
    pub fn needs_admin(self) -> bool {
        matches!(self, Source::RunMachine | Source::RunMachine32 | Source::FolderCommon)
    }
}

/// What Windows says about one entry.
#[derive(Serialize, Clone, Copy, Debug, PartialEq, Eq)]
#[serde(rename_all = "kebab-case")]
pub enum Approval {
    Enabled,
    Disabled,
    /// A value we don't recognise. Counted as running, shown as unknown.
    Unknown,
}

/// Reads a StartupApproved value. `None` means there is no value, which Windows treats as on.
pub fn approval(raw: Option<&[u8]>) -> Approval {
    match raw.and_then(|b| b.first()) {
        None => Approval::Enabled,
        Some(2) | Some(6) => Approval::Enabled,
        Some(3) | Some(7) => Approval::Disabled,
        Some(_) => Approval::Unknown,
    }
}

/// One line in the list, before the on/off flag is applied.
#[derive(Clone, Debug)]
pub struct RawItem {
    pub source: Source,
    /// The Run value name, or the shortcut's file name.
    pub name: String,
    /// The command line (empty for a Startup-folder shortcut, which we don't open).
    pub command: String,
    /// The StartupApproved value for this name, if present.
    pub approved: Option<Vec<u8>>,
}

/// One entry as the screen shows it.
#[derive(Serialize, Clone, Debug, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct Item {
    /// Stable key for the screen and later for undo: "<source>:<name>".
    pub id: String,
    pub name: String,
    pub source: Source,
    pub where_text: String,
    pub command: String,
    /// The program's file, cut out of the command line ("" when there is none).
    pub program: String,
    pub state: Approval,
    pub needs_admin: bool,
    /// Part of Windows or its security: the screen never offers to switch it off.
    pub protected: bool,
    /// Task Manager's High/Medium/Low label. Not stored anywhere we can read, so always
    /// `None` for now; the field is here so the screen's shape does not change if that changes.
    pub impact: Option<String>,
}

/// What the list says in total. `running` counts everything Windows will start.
#[derive(Serialize, Clone, Debug, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct StartupList {
    pub items: Vec<Item>,
    pub running: usize,
    pub switched_off: usize,
}

/// The program file named by a command line: `"C:\A B\x.exe" -min` and `C:\x.exe /s` both give the .exe.
pub fn program_of(command: &str) -> String {
    let c = command.trim();
    if let Some(rest) = c.strip_prefix('"') {
        return rest.split('"').next().unwrap_or("").to_string();
    }
    // Unquoted: the path may hold spaces ("C:\Program Files\x.exe /s"). Cut after the
    // first ".exe" (any case) if there is one, else at the first space.
    let lower = c.to_ascii_lowercase();
    if let Some(i) = lower.find(".exe") {
        return c[..i + 4].to_string();
    }
    c.split_whitespace().next().unwrap_or("").to_string()
}

/// Windows' own entries and its security tray, which are never offered for switching off.
/// By where the program lives (the Windows folder, Defender) or by name; deliberately small.
pub fn is_protected(name: &str, program: &str) -> bool {
    let p = program.replace('/', "\\").to_ascii_lowercase();
    let n = name.to_ascii_lowercase();
    p.starts_with("%windir%\\")
        || p.starts_with("%systemroot%\\")
        || p.contains(":\\windows\\")
        || p.contains("\\windows defender\\")
        || p.contains("\\windowsapps\\microsoft.sechealthui")
        || n == "securityhealth"
        || n.starts_with("windows defender")
        || n == "windowsdefender"
}

/// Turns what the registry gave us into the list: running items first, then by name.
pub fn build(raw: Vec<RawItem>) -> StartupList {
    let mut items: Vec<Item> = raw
        .into_iter()
        .filter(|r| !r.name.trim().is_empty())
        .map(|r| {
            let program = program_of(&r.command);
            Item {
                id: format!("{}:{}", r.source.key(), r.name),
                where_text: r.source.label().to_string(),
                state: approval(r.approved.as_deref()),
                needs_admin: r.source.needs_admin(),
                protected: is_protected(&r.name, &program),
                impact: None,
                program,
                name: r.name,
                source: r.source,
                command: r.command,
            }
        })
        .collect();
    items.sort_by(|a, b| {
        let off = |i: &Item| (i.state == Approval::Disabled) as u8;
        off(a).cmp(&off(b)).then_with(|| a.name.to_lowercase().cmp(&b.name.to_lowercase()))
    });
    let switched_off = items.iter().filter(|i| i.state == Approval::Disabled).count();
    StartupList { running: items.len() - switched_off, switched_off, items }
}

// ---- Switching an entry on or off -------------------------------------------------------
//
// Lathe does what Task Manager does: it writes the StartupApproved flag and leaves the Run
// value (or the shortcut) exactly where it is. Nothing is deleted, so the way back is the
// old flag, kept in the change log like every other change.

use crate::journal::{Journal, JournalEntry};
use crate::registry::{Hive, RegValue, Registry};

/// The tweak id every startup change carries in the change log.
pub const TWEAK_PREFIX: &str = "startup:";

const APPROVED_ROOT: &str = r"Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved";

/// The hive, key path and value name that hold this entry's flag.
pub fn flag_location(source: Source, name: &str) -> (Hive, String, String) {
    let hive = match source {
        Source::RunUser | Source::FolderUser => Hive::Hkcu,
        _ => Hive::Hklm,
    };
    (hive, format!("{APPROVED_ROOT}\\{}", source.approved_key()), name.to_string())
}

/// The 12-byte flag Task Manager writes: 02 when on (rest zero), 03 plus the time when off.
pub fn flag_value(enabled: bool, filetime: u64) -> RegValue {
    let mut bytes = vec![if enabled { 2 } else { 3 }, 0, 0, 0];
    bytes.extend(if enabled { 0u64 } else { filetime }.to_le_bytes());
    RegValue::Other { kind: 3, bytes }
}

fn is_flag(v: &RegValue) -> bool {
    matches!(v, RegValue::Other { kind: 3, bytes } if bytes.len() >= 4 && matches!(bytes[0], 2 | 3 | 6 | 7))
}

/// Whether a change-log entry is one of ours: the 12-byte flag of one named startup entry, in the hive and key
/// that entry's source uses. The log file can be edited by the user, so undo checks every part of the entry
/// before it writes anything, and writes nothing else: the id must be `startup:<source>:<name>` for the same
/// name as the value, the hive and key must be that source's own, a protected name is refused, and the values
/// must be exactly flag-sized.
pub fn owns(e: &JournalEntry) -> bool {
    let Some(rest) = e.tweak_id.strip_prefix(TWEAK_PREFIX) else { return false };
    if e.name.is_empty() || is_protected(&e.name, "") || !is_flag12(&e.after) || !e.before.as_ref().map_or(true, is_flag12) {
        return false;
    }
    [Source::RunUser, Source::RunMachine, Source::RunMachine32, Source::FolderUser, Source::FolderCommon].iter().any(|&s| {
        let (hive, path, name) = flag_location(s, &e.name);
        rest == format!("{}:{}", s.key(), e.name) && e.hive == hive && e.path.eq_ignore_ascii_case(&path) && e.name == name
    })
}

fn is_flag12(v: &RegValue) -> bool {
    matches!(v, RegValue::Other { kind: 3, bytes } if bytes.len() == 12 && matches!(bytes[0], 2 | 3 | 6 | 7))
}

/// What the change log and the screen show for one of our entries: (what, from, to).
pub fn describe(e: &JournalEntry) -> Option<(String, String, String)> {
    if !owns(e) {
        return None;
    }
    let word = |v: &Option<RegValue>| match v {
        Some(RegValue::Other { bytes, .. }) => match approval(Some(bytes)) {
            Approval::Disabled => "Switched off",
            _ => "Starts with Windows",
        },
        _ => "Starts with Windows",
    };
    Some((format!("Startup: {}", e.name), word(&e.before).to_string(), word(&Some(e.after.clone())).to_string()))
}

/// Why one entry may not be switched, or `None` if it may. (Switching to the state it is
/// already in is not a refusal: `switch` just does nothing.)
pub fn refusal(item: &Item, elevated: bool) -> Option<String> {
    if item.protected {
        return Some(format!("{} is part of Windows or its security, so Lathe leaves it alone.", item.name));
    }
    if item.needs_admin && !elevated {
        return Some(format!("{} starts for every user, so changing it needs Lathe to run as administrator.", item.name));
    }
    None
}

/// Switches one entry on or off. The change log is saved before the flag is written, and if the
/// write is refused the entry is taken out again, the same order the registry tweaks use.
/// `item` must come from a fresh listing. Returns Ok(false) when there was nothing to change.
pub fn switch(
    reg: &mut dyn Registry,
    journal: &mut Journal,
    item: &Item,
    enable: bool,
    elevated: bool,
    now: &str,
    filetime: u64,
    save: &mut dyn FnMut(&Journal) -> Result<(), String>,
) -> Result<bool, String> {
    if let Some(why) = refusal(item, elevated) {
        return Err(why);
    }
    if (item.state == Approval::Disabled) == !enable && item.state != Approval::Unknown {
        return Ok(false);
    }
    let (hive, path, name) = flag_location(item.source, &item.name);
    let before = reg.get(hive, &path, &name)?;
    let after = flag_value(enable, filetime);
    journal.entries.insert(
        0,
        JournalEntry {
            id: format!("j{}-{}", now.replace([' ', ':', '-'], ""), journal.entries.len()),
            time: now.to_string(),
            tweak_id: format!("{TWEAK_PREFIX}{}", item.id),
            hive,
            path: path.clone(),
            name: name.clone(),
            before,
            after: after.clone(),
            reverted: false,
            pending: true,
        },
    );
    if let Err(e) = save(journal) {
        journal.entries.remove(0);
        return Err(format!("The change log could not be saved, so nothing was changed: {e}"));
    }
    if let Err(e) = reg.set(hive, &path, &name, &after) {
        journal.entries.remove(0);
        return match save(journal) {
            Ok(()) => Err(e),
            Err(e2) => Err(format!("{e}; the change log could not be cleaned up afterwards: {e2}")),
        };
    }
    journal.entries[0].pending = false;
    let _ = save(journal);
    Ok(true)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn raw(source: Source, name: &str, command: &str, approved: Option<Vec<u8>>) -> RawItem {
        RawItem { source, name: name.into(), command: command.into(), approved }
    }
    fn blob(first: u8) -> Vec<u8> {
        let mut v = vec![first, 0, 0, 0];
        v.extend([0u8; 8]);
        v
    }

    #[test]
    fn first_byte_decides_whether_windows_runs_it() {
        assert_eq!(approval(None), Approval::Enabled);
        assert_eq!(approval(Some(&blob(2))), Approval::Enabled);
        assert_eq!(approval(Some(&blob(6))), Approval::Enabled);
        assert_eq!(approval(Some(&blob(3))), Approval::Disabled);
        assert_eq!(approval(Some(&blob(7))), Approval::Disabled);
    }

    #[test]
    fn a_value_we_do_not_recognise_is_unknown_and_counts_as_running() {
        assert_eq!(approval(Some(&blob(9))), Approval::Unknown);
        assert_eq!(approval(Some(&[])), Approval::Enabled, "an empty value is the same as none");
        let list = build(vec![raw(Source::RunUser, "Odd", "odd.exe", Some(blob(9)))]);
        assert_eq!(list.running, 1);
        assert_eq!(list.switched_off, 0);
    }

    #[test]
    fn program_is_cut_out_of_quoted_and_unquoted_commands() {
        assert_eq!(program_of(r#""C:\Program Files\Foo Bar\foo.exe" -minimized"#), r"C:\Program Files\Foo Bar\foo.exe");
        assert_eq!(program_of(r"C:\Program Files\Foo\foo.EXE /silent"), r"C:\Program Files\Foo\foo.EXE");
        assert_eq!(program_of(r"C:\tools\run.bat now"), r"C:\tools\run.bat");
        assert_eq!(program_of("  "), "");
        assert_eq!(program_of(r#""unterminated"#), "unterminated");
    }

    #[test]
    fn switched_off_items_sort_last_and_are_not_counted_as_running() {
        let list = build(vec![
            raw(Source::RunUser, "zeta", "z.exe", None),
            raw(Source::RunUser, "Discord", "d.exe", Some(blob(3))),
            raw(Source::RunMachine, "alpha", "a.exe", Some(blob(2))),
        ]);
        let names: Vec<&str> = list.items.iter().map(|i| i.name.as_str()).collect();
        assert_eq!(names, ["alpha", "zeta", "Discord"]);
        assert_eq!((list.running, list.switched_off), (2, 1));
    }

    #[test]
    fn each_source_reads_its_own_approval_key_and_says_if_it_needs_admin() {
        assert_eq!(Source::RunMachine32.approved_key(), "Run32");
        assert_eq!(Source::FolderCommon.approved_key(), "StartupFolder");
        assert_eq!(Source::RunUser.approved_key(), "Run");
        assert!(Source::RunMachine.needs_admin());
        assert!(!Source::RunUser.needs_admin());
        let list = build(vec![raw(Source::FolderCommon, "x.lnk", "", None)]);
        assert!(list.items[0].needs_admin);
        assert_eq!(list.items[0].program, "");
    }

    #[test]
    fn windows_and_security_entries_are_protected_and_others_are_not() {
        assert!(is_protected("SecurityHealth", r"%windir%\system32\SecurityHealthSystray.exe"));
        assert!(is_protected("Whatever", r"C:\Windows\System32\x.exe"));
        assert!(is_protected("Windows Defender", ""));
        assert!(is_protected("MsMpEng", r"C:\Program Files\Windows Defender\MSASCui.exe"));
        assert!(!is_protected("Discord", r"C:\Users\a\AppData\Local\Discord\Update.exe"));
        assert!(!is_protected("NotWindowsish", r"D:\Program Files\windowsmaker\x.exe"));
    }

    #[test]
    fn items_carry_a_stable_id_and_no_made_up_impact() {
        let list = build(vec![raw(Source::RunMachine32, "Steam", r#""C:\Steam\steam.exe" -silent"#, None)]);
        assert_eq!(list.items[0].id, "run-machine32:Steam");
        assert_eq!(list.items[0].impact, None);
        assert!(!list.items[0].protected);
    }

    #[test]
    fn blank_names_are_dropped() {
        assert!(build(vec![raw(Source::RunUser, "  ", "x.exe", None)]).items.is_empty());
    }

    // ---- switching ----

    use crate::journal::{revert, Journal};
    use crate::registry::{Hive, MemoryRegistry, RegValue, Registry};

    const RUN_USER: &str = r"Software\Microsoft\Windows\CurrentVersion\Run";

    fn item(source: Source, name: &str, command: &str, approved: Option<Vec<u8>>) -> Item {
        build(vec![raw(source, name, command, approved)]).items.remove(0)
    }
    fn flag(reg: &MemoryRegistry, source: Source, name: &str) -> Option<RegValue> {
        let (h, p, n) = flag_location(source, name);
        reg.get(h, &p, &n).unwrap()
    }
    fn go(reg: &mut MemoryRegistry, j: &mut Journal, it: &Item, enable: bool, elevated: bool) -> Result<bool, String> {
        switch(reg, j, it, enable, elevated, "2026-12-22 07:00:00", 133_000_000_000_000_000, &mut |_| Ok(()))
    }

    #[test]
    fn switching_off_writes_the_flag_leaves_the_run_value_and_undo_puts_it_back() {
        let mut reg = MemoryRegistry::default();
        reg.set(Hive::Hkcu, RUN_USER, "Discord", &RegValue::Str(r"C:\d\Update.exe".into())).unwrap();
        let mut j = Journal::default();
        let it = item(Source::RunUser, "Discord", r"C:\d\Update.exe", None);
        assert_eq!(go(&mut reg, &mut j, &it, false, false), Ok(true));
        assert_eq!(approval(match &flag(&reg, Source::RunUser, "Discord") { Some(RegValue::Other { bytes, .. }) => Some(bytes.as_slice()), _ => None }), Approval::Disabled);
        assert_eq!(reg.get(Hive::Hkcu, RUN_USER, "Discord").unwrap(), Some(RegValue::Str(r"C:\d\Update.exe".into())), "the Run value is never touched");
        assert_eq!(j.entries.len(), 1);
        assert!(!j.entries[0].pending);
        let id = j.entries[0].id.clone();
        revert(&mut reg, &mut j, &id).unwrap();
        assert_eq!(flag(&reg, Source::RunUser, "Discord"), None, "there was no flag before, so there is none now");
        assert!(j.entries[0].reverted);
    }

    #[test]
    fn undo_puts_back_the_flag_that_was_there() {
        let mut reg = MemoryRegistry::default();
        let (h, p, n) = flag_location(Source::RunUser, "Steam");
        reg.set(h, &p, &n, &flag_value(true, 0)).unwrap();
        let mut j = Journal::default();
        let it = item(Source::RunUser, "Steam", "steam.exe", Some(blob(2)));
        go(&mut reg, &mut j, &it, false, false).unwrap();
        let id = j.entries[0].id.clone();
        revert(&mut reg, &mut j, &id).unwrap();
        assert_eq!(flag(&reg, Source::RunUser, "Steam"), Some(flag_value(true, 0)));
    }

    #[test]
    fn switching_back_on_is_its_own_logged_change() {
        let mut reg = MemoryRegistry::default();
        let mut j = Journal::default();
        let on = item(Source::RunUser, "App", "a.exe", None);
        go(&mut reg, &mut j, &on, false, false).unwrap();
        let mut off_blob = vec![3u8, 0, 0, 0];
        off_blob.extend([1u8; 8]);
        let off = item(Source::RunUser, "App", "a.exe", Some(off_blob));
        assert_eq!(go(&mut reg, &mut j, &off, true, false), Ok(true));
        assert_eq!(j.entries.len(), 2);
        assert_eq!(flag(&reg, Source::RunUser, "App"), Some(flag_value(true, 0)));
    }

    #[test]
    fn already_in_that_state_changes_and_logs_nothing() {
        let mut reg = MemoryRegistry::default();
        let mut j = Journal::default();
        assert_eq!(go(&mut reg, &mut j, &item(Source::RunUser, "A", "a.exe", None), true, false), Ok(false));
        assert_eq!(go(&mut reg, &mut j, &item(Source::RunUser, "B", "b.exe", Some(blob(3))), false, false), Ok(false));
        assert!(j.entries.is_empty());
        assert!(reg.values.is_empty());
    }

    #[test]
    fn protected_and_every_user_entries_are_refused_without_admin() {
        let mut reg = MemoryRegistry::default();
        let mut j = Journal::default();
        let sec = item(Source::RunMachine, "SecurityHealth", r"%windir%\system32\SecurityHealthSystray.exe", None);
        assert!(go(&mut reg, &mut j, &sec, false, true).unwrap_err().contains("leaves it alone"), "protected even for an administrator");
        let all = item(Source::RunMachine, "Vendor", r"C:\v\v.exe", None);
        assert!(go(&mut reg, &mut j, &all, false, false).unwrap_err().contains("administrator"));
        assert_eq!(go(&mut reg, &mut j, &all, false, true), Ok(true), "with admin rights it goes ahead, under HKLM");
        assert_eq!(j.entries[0].hive, Hive::Hklm);
        assert!(reg.values.keys().all(|(h, _, _)| *h == Hive::Hklm));
    }

    #[test]
    fn a_log_that_cannot_be_saved_means_nothing_is_written() {
        let mut reg = MemoryRegistry::default();
        let mut j = Journal::default();
        let it = item(Source::RunUser, "X", "x.exe", None);
        let r = switch(&mut reg, &mut j, &it, false, false, "2026-12-22 07:00:00", 1, &mut |_| Err("disk full".into()));
        assert!(r.unwrap_err().contains("nothing was changed"));
        assert!(reg.values.is_empty() && j.entries.is_empty());
    }

    struct Refusing(MemoryRegistry);
    impl Registry for Refusing {
        fn get(&self, h: Hive, p: &str, n: &str) -> crate::registry::Result<Option<RegValue>> { self.0.get(h, p, n) }
        fn set(&mut self, _: Hive, _: &str, _: &str, _: &RegValue) -> crate::registry::Result<()> { Err("Access is denied".into()) }
        fn delete(&mut self, h: Hive, p: &str, n: &str) -> crate::registry::Result<()> { self.0.delete(h, p, n) }
        fn key_exists(&self, h: Hive, p: &str) -> crate::registry::Result<bool> { self.0.key_exists(h, p) }
    }

    #[test]
    fn a_refused_write_leaves_no_entry_in_the_log() {
        let mut reg = Refusing(MemoryRegistry::default());
        let mut j = Journal::default();
        let it = item(Source::RunUser, "X", "x.exe", None);
        let r = switch(&mut reg, &mut j, &it, false, false, "2026-12-22 07:00:00", 1, &mut |_| Ok(()));
        assert_eq!(r, Err("Access is denied".into()));
        assert!(j.entries.is_empty());
    }

    #[test]
    fn undo_never_writes_outside_a_startup_flag_even_if_the_log_file_was_edited() {
        let mut reg = MemoryRegistry::default();
        let mut j = Journal::default();
        let it = item(Source::RunUser, "Discord", "d.exe", None);
        go(&mut reg, &mut j, &it, false, false).unwrap();
        // Someone edits the log so the entry points at a Run key and carries a command string.
        let mut bad = j.entries[0].clone();
        bad.id = "evil".into();
        bad.path = RUN_USER.into();
        bad.before = Some(RegValue::Str("calc.exe".into()));
        bad.after = RegValue::Str("calc.exe".into());
        j.entries.insert(0, bad);
        let r = revert(&mut reg, &mut j, "evil");
        assert!(r.is_err());
        assert_eq!(reg.get(Hive::Hkcu, RUN_USER, "Discord").unwrap(), None);
        // And a flag entry whose "before" is not flag-shaped is refused too.
        let mut bad2 = j.entries[1].clone();
        bad2.id = "evil2".into();
        bad2.before = Some(RegValue::Dword(1));
        j.entries.insert(0, bad2);
        assert!(revert(&mut reg, &mut j, "evil2").is_err());
        assert!(describe(&j.entries[0]).is_none());
    }

    #[test]
    fn undo_leaves_a_flag_alone_if_it_was_changed_after_lathe_set_it() {
        let mut reg = MemoryRegistry::default();
        let mut j = Journal::default();
        let it = item(Source::RunUser, "Discord", "d.exe", None);
        go(&mut reg, &mut j, &it, false, false).unwrap();
        let (h, p, n) = flag_location(Source::RunUser, "Discord");
        reg.set(h, &p, &n, &flag_value(true, 0)).unwrap(); // the user switched it back on in Task Manager
        let id = j.entries[0].id.clone();
        assert!(revert(&mut reg, &mut j, &id).is_err());
        assert_eq!(flag(&reg, Source::RunUser, "Discord"), Some(flag_value(true, 0)));
    }

    #[test]
    fn the_log_says_it_in_words() {
        let mut reg = MemoryRegistry::default();
        let mut j = Journal::default();
        go(&mut reg, &mut j, &item(Source::RunUser, "Discord", "d.exe", None), false, false).unwrap();
        let (what, from, to) = describe(&j.entries[0]).unwrap();
        assert_eq!((what.as_str(), from.as_str(), to.as_str()), ("Startup: Discord", "Starts with Windows", "Switched off"));
    }

    fn doctored(tweak_id: &str, hive: Hive, path: &str, name: &str, before: Option<RegValue>, after: RegValue) -> JournalEntry {
        JournalEntry { id: "j1".into(), time: "t".into(), tweak_id: tweak_id.into(), hive, path: path.into(), name: name.into(), before, after, reverted: false, pending: false }
    }

    #[test]
    fn a_doctored_change_log_entry_is_not_owned_unless_every_part_matches_one_startup_entry() {
        let key = format!("{APPROVED_ROOT}\\Run");
        let on = flag_value(true, 0);
        let off = flag_value(false, 1);
        // A genuine entry for a user Run value.
        assert!(owns(&doctored("startup:run-user:Discord", Hive::Hkcu, &key, "Discord", Some(on.clone()), off.clone())));
        // The tester's probe: any id, HKLM, a protected name and a 100,004-byte blob.
        let big = RegValue::Other { kind: 3, bytes: vec![3; 100_004] };
        assert!(!owns(&doctored("startup:anything-at-all", Hive::Hklm, &key, "SecurityHealth", Some(big.clone()), off.clone())));
        // Each part on its own.
        assert!(!owns(&doctored("startup:run-user:Discord", Hive::Hkcu, &key, "Discord", Some(big), off.clone())), "a flag is exactly 12 bytes");
        assert!(!owns(&doctored("startup:run-user:Discord", Hive::Hkcu, &key, "Discord", None, RegValue::Other { kind: 3, bytes: vec![3, 0, 0, 0] })), "after too short");
        assert!(!owns(&doctored("startup:run-user:Other", Hive::Hkcu, &key, "Discord", None, off.clone())), "id names a different entry");
        assert!(!owns(&doctored("startup:run-machine:Discord", Hive::Hkcu, &key, "Discord", None, off.clone())), "that source lives in HKLM");
        assert!(!owns(&doctored("startup:run-user:Discord", Hive::Hklm, &key, "Discord", None, off.clone())), "wrong hive for the source");
        assert!(!owns(&doctored("startup:run-user:Discord", Hive::Hkcu, &format!("{APPROVED_ROOT}\\StartupFolder"), "Discord", None, off.clone())), "wrong key for the source");
        assert!(!owns(&doctored("startup:run-user:SecurityHealth", Hive::Hkcu, &key, "SecurityHealth", None, off.clone())), "protected names are refused even if the id matches");
        assert!(!owns(&doctored("startup:run-user:", Hive::Hkcu, &key, "", None, off.clone())), "empty name");
        assert!(!owns(&doctored("run-user:Discord", Hive::Hkcu, &key, "Discord", None, off.clone())), "missing prefix");
        // An entry for the machine-wide Run key needs HKLM.
        assert!(owns(&doctored("startup:run-machine:Steam", Hive::Hklm, &key, "Steam", None, off)));
    }
}
