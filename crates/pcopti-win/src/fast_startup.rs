//! Reads the two registry values behind Fast Startup. Read-only.

use pcopti_core::fast_startup::{build, FastStartup};
use pcopti_core::registry::{Hive, RegValue, Registry};

const HIBERBOOT_KEY: &str = r"SYSTEM\CurrentControlSet\Control\Session Manager\Power";
const HIBERNATE_KEY: &str = r"SYSTEM\CurrentControlSet\Control\Power";

fn dword(reg: &dyn Registry, key: &str, name: &str) -> Option<u32> {
    match reg.get(Hive::Hklm, key, name) {
        Ok(Some(RegValue::Dword(n))) => Some(n),
        _ => None,
    }
}

pub fn read_with(reg: &dyn Registry) -> FastStartup {
    build(dword(reg, HIBERBOOT_KEY, "HiberbootEnabled"), dword(reg, HIBERNATE_KEY, "HibernateEnabled"))
}

pub fn read() -> FastStartup {
    read_with(&crate::winreg_impl::WinRegistry)
}

#[cfg(test)]
mod tests {
    use super::*;
    use pcopti_core::fast_startup::State;
    use pcopti_core::registry::MemoryRegistry;

    #[test]
    fn the_two_values_are_read_from_their_own_keys() {
        let mut r = MemoryRegistry::default();
        assert_eq!(read_with(&r).state, State::Unknown, "nothing there: unknown, not off");
        r.set(Hive::Hklm, HIBERBOOT_KEY, "HiberbootEnabled", &RegValue::Dword(1)).unwrap();
        r.set(Hive::Hklm, HIBERNATE_KEY, "HibernateEnabled", &RegValue::Dword(1)).unwrap();
        assert_eq!(read_with(&r).state, State::On);
        r.set(Hive::Hklm, HIBERNATE_KEY, "HibernateEnabled", &RegValue::Dword(0)).unwrap();
        assert_eq!(read_with(&r).state, State::Off);
        // A value of the wrong type is unreadable, not "off".
        r.set(Hive::Hklm, HIBERBOOT_KEY, "HiberbootEnabled", &RegValue::Str("1".into())).unwrap();
        assert_eq!(read_with(&r).state, State::Unknown);
    }
}
