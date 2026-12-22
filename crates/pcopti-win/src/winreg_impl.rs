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
    /// A registry value as the bytes and type number Windows stores.
    fn to_raw(v: &RegValue) -> winreg::RegValue {
        fn wide(s: &str, extra_nul: bool) -> Vec<u8> {
            let mut w: Vec<u16> = s.encode_utf16().collect();
            w.push(0);
            if extra_nul {
                w.push(0);
            }
            w.iter().flat_map(|c| c.to_le_bytes()).collect()
        }
        match v {
            RegValue::Dword(n) => winreg::RegValue { bytes: n.to_le_bytes().to_vec(), vtype: REG_DWORD },
            RegValue::Qword(n) => winreg::RegValue { bytes: n.to_le_bytes().to_vec(), vtype: REG_QWORD },
            RegValue::Str(s) => winreg::RegValue { bytes: wide(s, false), vtype: REG_SZ },
            RegValue::ExpandStr(s) => winreg::RegValue { bytes: wide(s, false), vtype: REG_EXPAND_SZ },
            RegValue::MultiStr(list) => {
                // Each string ends with a nul and the list ends with one more.
                let mut w: Vec<u16> = Vec::new();
                for s in list {
                    w.extend(s.encode_utf16());
                    w.push(0);
                }
                w.push(0);
                winreg::RegValue { bytes: w.iter().flat_map(|c| c.to_le_bytes()).collect(), vtype: REG_MULTI_SZ }
            }
            RegValue::Other { kind, bytes } => winreg::RegValue { bytes: bytes.clone(), vtype: other_type(*kind) },
        }
    }

    fn other_type(kind: u32) -> winreg::enums::RegType {
        use winreg::enums::*;
        match kind {
            0 => REG_NONE,
            3 => REG_BINARY,
            6 => REG_LINK,
            8 => REG_RESOURCE_LIST,
            9 => REG_FULL_RESOURCE_DESCRIPTOR,
            10 => REG_RESOURCE_REQUIREMENTS_LIST,
            _ => REG_BINARY,
        }
    }

    fn type_number(t: &winreg::enums::RegType) -> u32 {
        use winreg::enums::*;
        match t {
            REG_NONE => 0,
            REG_BINARY => 3,
            REG_LINK => 6,
            REG_RESOURCE_LIST => 8,
            REG_FULL_RESOURCE_DESCRIPTOR => 9,
            REG_RESOURCE_REQUIREMENTS_LIST => 10,
            _ => 3,
        }
    }

    fn from_raw(raw: &winreg::RegValue) -> std::io::Result<RegValue> {
        use winreg::types::FromRegValue;
        Ok(match raw.vtype {
            REG_DWORD => RegValue::Dword(u32::from_reg_value(raw)?),
            REG_QWORD => RegValue::Qword(u64::from_reg_value(raw)?),
            REG_SZ => RegValue::Str(String::from_reg_value(raw)?),
            REG_EXPAND_SZ => RegValue::ExpandStr(String::from_reg_value(raw)?),
            REG_MULTI_SZ => RegValue::MultiStr(Vec::<String>::from_reg_value(raw)?.into_iter().filter(|s| !s.is_empty()).collect()),
            ref other => RegValue::Other { kind: type_number(other), bytes: raw.bytes.to_vec() },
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
            // Read the value with the type it really has, so putting it back later keeps that type.
            let raw = match key.get_raw_value(name) {
                Ok(r) => r,
                Err(e) if e.kind() == ErrorKind::NotFound => return Ok(None),
                Err(e) => return Err(err(hive, path, name, e)),
            };
            from_raw(&raw).map(Some).map_err(|e| err(hive, path, name, e))
        }

        fn set(&mut self, hive: Hive, path: &str, name: &str, value: &RegValue) -> Result<()> {
            let (key, _) = root(hive).create_subkey_with_flags(path, KEY_WRITE).map_err(|e| err(hive, path, name, e))?;
            key.set_raw_value(name, &to_raw(value)).map_err(|e| err(hive, path, name, e))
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

        fn key_exists(&self, hive: Hive, path: &str) -> Result<bool> {
            match root(hive).open_subkey_with_flags(path, KEY_READ) {
                Ok(_) => Ok(true),
                Err(e) if e.kind() == ErrorKind::NotFound => Ok(false),
                Err(e) => Err(err(hive, path, "", e)),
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
        fn key_exists(&self, _: Hive, _: &str) -> Result<bool> {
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
