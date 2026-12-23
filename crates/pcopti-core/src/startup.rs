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
}
