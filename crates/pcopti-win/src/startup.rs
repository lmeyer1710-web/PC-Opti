//! Reads the programs that start with Windows: the Run keys and the two Startup folders,
//! plus the on/off flag Task Manager keeps for each. Read-only.

use pcopti_core::startup::{self, RawItem, StartupList};

/// Everything that starts with Windows. On other systems the list is empty.
pub fn list() -> StartupList {
    startup::build(read())
}

/// How many programs Windows will start (switched-off ones are not counted).
pub fn running_count() -> usize {
    list().running
}

#[cfg(windows)]
fn read() -> Vec<RawItem> {
    use pcopti_core::startup::Source;
    use winreg::enums::*;
    use winreg::{RegKey, HKEY};

    let approved_path = |key: &str| format!(r"Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\{key}");
    let hive_of = |s: Source| -> HKEY {
        match s {
            Source::RunUser | Source::FolderUser => HKEY_CURRENT_USER,
            _ => HKEY_LOCAL_MACHINE,
        }
    };
    let approved = |s: Source, name: &str| -> Option<Vec<u8>> {
        RegKey::predef(hive_of(s)).open_subkey_with_flags(approved_path(s.approved_key()), KEY_READ).ok().and_then(|k| k.get_raw_value(name).ok()).map(|v| v.bytes)
    };

    let mut out = Vec::new();
    let runs = [
        (Source::RunUser, HKEY_CURRENT_USER, r"Software\Microsoft\Windows\CurrentVersion\Run"),
        (Source::RunMachine, HKEY_LOCAL_MACHINE, r"SOFTWARE\Microsoft\Windows\CurrentVersion\Run"),
        (Source::RunMachine32, HKEY_LOCAL_MACHINE, r"SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run"),
    ];
    for (source, hive, path) in runs {
        let Ok(key) = RegKey::predef(hive).open_subkey_with_flags(path, KEY_READ) else { continue };
        for (name, value) in key.enum_values().flatten() {
            let command = String::from_utf16_lossy(
                &value.bytes.chunks_exact(2).map(|c| u16::from_le_bytes([c[0], c[1]])).take_while(|&c| c != 0).collect::<Vec<u16>>(),
            );
            out.push(RawItem { source, approved: approved(source, &name), name, command });
        }
    }
    let folders = [
        (Source::FolderUser, std::env::var_os("APPDATA").map(|p| std::path::PathBuf::from(p).join(r"Microsoft\Windows\Start Menu\Programs\Startup"))),
        (Source::FolderCommon, std::env::var_os("ProgramData").map(|p| std::path::PathBuf::from(p).join(r"Microsoft\Windows\Start Menu\Programs\StartUp"))),
    ];
    for (source, dir) in folders {
        let Some(dir) = dir else { continue };
        let Ok(entries) = std::fs::read_dir(dir) else { continue };
        for e in entries.flatten() {
            let name = e.file_name().to_string_lossy().to_string();
            if name.eq_ignore_ascii_case("desktop.ini") {
                continue;
            }
            out.push(RawItem { source, approved: approved(source, &name), name, command: String::new() });
        }
    }
    out
}

#[cfg(not(windows))]
fn read() -> Vec<RawItem> {
    Vec::new()
}

#[cfg(test)]
mod tests {
    #[test]
    fn off_windows_the_list_is_empty() {
        #[cfg(not(windows))]
        assert_eq!(super::list().items.len(), 0);
    }
}
