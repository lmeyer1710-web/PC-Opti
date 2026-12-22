use pcopti_core::registry::Result;
use pcopti_core::{Hive, RegValue, Registry};

/// The real Windows registry (64-bit view).
pub struct WinRegistry;

#[cfg(windows)]
mod imp {
    use super::*;
    use std::io::ErrorKind;
    use winreg::enums::*;
    use winreg::RegKey;

    fn root(h: Hive) -> RegKey {
        RegKey::predef(match h {
            Hive::Hklm => HKEY_LOCAL_MACHINE,
            Hive::Hkcu => HKEY_CURRENT_USER,
        })
    }
    fn err(h: Hive, path: &str, name: &str, e: std::io::Error) -> String {
        if e.kind() == ErrorKind::PermissionDenied {
            format!("Access denied writing {h}\\{path}\\{name}. Run PC-Opti as administrator.")
        } else {
            format!("{h}\\{path}\\{name}: {e}")
        }
    }

    impl Registry for WinRegistry {
        fn get(&self, hive: Hive, path: &str, name: &str) -> Result<Option<RegValue>> {
            let key = match root(hive).open_subkey_with_flags(path, KEY_READ) {
                Ok(k) => k,
                Err(e) if e.kind() == ErrorKind::NotFound => return Ok(None),
                Err(e) => return Err(err(hive, path, name, e)),
            };
            match key.get_value::<u32, _>(name) {
                Ok(n) => Ok(Some(RegValue::Dword(n))),
                Err(e) if e.kind() == ErrorKind::NotFound => Ok(None),
                // Not a DWORD: read it as text. Other types are not used by any tweak.
                Err(_) => match key.get_value::<String, _>(name) {
                    Ok(s) => Ok(Some(RegValue::Str(s))),
                    Err(e) if e.kind() == ErrorKind::NotFound => Ok(None),
                    Err(e) => Err(err(hive, path, name, e)),
                },
            }
        }

        fn set(&mut self, hive: Hive, path: &str, name: &str, value: &RegValue) -> Result<()> {
            let (key, _) = root(hive).create_subkey_with_flags(path, KEY_WRITE).map_err(|e| err(hive, path, name, e))?;
            match value {
                RegValue::Dword(n) => key.set_value(name, n),
                RegValue::Str(s) => key.set_value(name, s),
            }
            .map_err(|e| err(hive, path, name, e))
        }

        fn delete(&mut self, hive: Hive, path: &str, name: &str) -> Result<()> {
            let key = match root(hive).open_subkey_with_flags(path, KEY_WRITE) {
                Ok(k) => k,
                Err(e) if e.kind() == ErrorKind::NotFound => return Ok(()),
                Err(e) => return Err(err(hive, path, name, e)),
            };
            match key.delete_value(name) {
                Ok(()) => Ok(()),
                Err(e) if e.kind() == ErrorKind::NotFound => Ok(()),
                Err(e) => Err(err(hive, path, name, e)),
            }
        }
    }

    /// Writing under HKLM\SOFTWARE needs administrator rights, so this is a reliable test for them.
    pub fn is_elevated() -> bool {
        RegKey::predef(HKEY_LOCAL_MACHINE).open_subkey_with_flags("SOFTWARE", KEY_WRITE).is_ok()
    }

    /// Number of values under both Run keys: the programs that start with Windows.
    pub fn startup_programs() -> Vec<String> {
        let mut out = Vec::new();
        for (hive, path) in [(HKEY_LOCAL_MACHINE, r"SOFTWARE\Microsoft\Windows\CurrentVersion\Run"), (HKEY_CURRENT_USER, r"Software\Microsoft\Windows\CurrentVersion\Run")] {
            if let Ok(k) = RegKey::predef(hive).open_subkey_with_flags(path, KEY_READ) {
                out.extend(k.enum_values().filter_map(|v| v.ok()).map(|(name, _)| name));
            }
        }
        out
    }

    /// A string value, or "" if it is missing.
    pub fn read_string(path: &str, name: &str) -> String {
        RegKey::predef(HKEY_LOCAL_MACHINE).open_subkey_with_flags(path, KEY_READ).and_then(|k| k.get_value::<String, _>(name)).unwrap_or_default()
    }

    /// Everything in Windows' installed-programs list (all three Uninstall locations).
    pub fn installed_programs() -> Vec<InstalledProgram> {
        let mut out = Vec::new();
        let unins = r"SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall";
        let unins32 = r"SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall";
        for (hive, path) in [(HKEY_LOCAL_MACHINE, unins), (HKEY_LOCAL_MACHINE, unins32), (HKEY_CURRENT_USER, unins)] {
            let Ok(root) = RegKey::predef(hive).open_subkey_with_flags(path, KEY_READ) else { continue };
            for name in root.enum_keys().flatten() {
                let Ok(k) = root.open_subkey_with_flags(&name, KEY_READ) else { continue };
                let get = |v: &str| k.get_value::<String, _>(v).unwrap_or_default();
                let display = get("DisplayName");
                if !display.is_empty() {
                    out.push(InstalledProgram { name: display, publisher: get("Publisher"), location: get("InstallLocation") });
                }
            }
        }
        out
    }

    /// A string value under HKEY_CURRENT_USER, or "" if it is missing.
    pub fn read_user_string(path: &str, name: &str) -> String {
        RegKey::predef(HKEY_CURRENT_USER).open_subkey_with_flags(path, KEY_READ).and_then(|k| k.get_value::<String, _>(name)).unwrap_or_default()
    }
}

#[cfg(not(windows))]
mod imp {
    use super::*;
    use crate::NOT_WINDOWS;
    impl Registry for WinRegistry {
        fn get(&self, _: Hive, _: &str, _: &str) -> Result<Option<RegValue>> {
            Err(NOT_WINDOWS.into())
        }
        fn set(&mut self, _: Hive, _: &str, _: &str, _: &RegValue) -> Result<()> {
            Err(NOT_WINDOWS.into())
        }
        fn delete(&mut self, _: Hive, _: &str, _: &str) -> Result<()> {
            Err(NOT_WINDOWS.into())
        }
    }
    pub fn is_elevated() -> bool {
        false
    }
    pub fn startup_programs() -> Vec<String> {
        vec![]
    }
    pub fn read_string(_: &str, _: &str) -> String {
        String::new()
    }
    pub fn read_user_string(_: &str, _: &str) -> String {
        String::new()
    }
    pub fn installed_programs() -> Vec<InstalledProgram> {
        vec![]
    }
}

/// One line of Windows' installed-programs list.
#[derive(Debug, Clone)]
pub struct InstalledProgram {
    pub name: String,
    pub publisher: String,
    pub location: String,
}

pub use imp::{installed_programs, is_elevated, read_string, read_user_string, startup_programs};
