use serde::{Deserialize, Serialize};
use std::collections::HashMap;
use std::fmt;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum Hive {
    Hklm,
    Hkcu,
}

impl fmt::Display for Hive {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(match self {
            Hive::Hklm => "HKLM",
            Hive::Hkcu => "HKCU",
        })
    }
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "type", content = "value")]
pub enum RegValue {
    Dword(u32),
    /// REG_SZ.
    Str(String),
    /// REG_EXPAND_SZ, kept as its own type so putting an old value back keeps the type it had.
    ExpandStr(String),
    /// REG_MULTI_SZ.
    MultiStr(Vec<String>),
    /// REG_QWORD.
    Qword(u64),
    /// Any other type, as raw bytes, with its registry type number.
    Other { kind: u32, bytes: Vec<u8> },
}

impl fmt::Display for RegValue {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            RegValue::Dword(0xFFFF_FFFF) => f.write_str("0xFFFFFFFF"),
            RegValue::Dword(n) => write!(f, "{n}"),
            RegValue::Str(s) | RegValue::ExpandStr(s) => f.write_str(s),
            RegValue::MultiStr(v) => f.write_str(&v.join(" | ")),
            RegValue::Qword(n) => write!(f, "{n}"),
            RegValue::Other { kind, bytes } => write!(f, "({} bytes, type {kind})", bytes.len()),
        }
    }
}

/// Shown when a value does not exist yet.
pub fn show(v: &Option<RegValue>) -> String {
    v.as_ref().map_or("(not set)".to_string(), |v| v.to_string())
}

pub type Result<T> = std::result::Result<T, String>;

pub trait Registry {
    fn get(&self, hive: Hive, path: &str, name: &str) -> Result<Option<RegValue>>;
    /// Creates the key if it is missing.
    fn set(&mut self, hive: Hive, path: &str, name: &str, value: &RegValue) -> Result<()>;
    /// Deleting a value that is already absent is not an error.
    fn delete(&mut self, hive: Hive, path: &str, name: &str) -> Result<()>;
}

/// In-memory registry for tests.
#[derive(Default)]
pub struct MemoryRegistry {
    pub values: HashMap<(Hive, String, String), RegValue>,
}

impl Registry for MemoryRegistry {
    fn get(&self, hive: Hive, path: &str, name: &str) -> Result<Option<RegValue>> {
        Ok(self.values.get(&(hive, path.to_string(), name.to_string())).cloned())
    }
    fn set(&mut self, hive: Hive, path: &str, name: &str, value: &RegValue) -> Result<()> {
        self.values.insert((hive, path.to_string(), name.to_string()), value.clone());
        Ok(())
    }
    fn delete(&mut self, hive: Hive, path: &str, name: &str) -> Result<()> {
        self.values.remove(&(hive, path.to_string(), name.to_string()));
        Ok(())
    }
}
