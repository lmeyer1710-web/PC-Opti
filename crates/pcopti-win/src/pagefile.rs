//! Reads RAM, commit use and limit (`GlobalMemoryStatusEx`) and the page file setting
//! (`PagingFiles` under Session Manager\Memory Management). Read-only: never changes a setting.

use pcopti_core::pagefile::{build, PageFileView};
use pcopti_core::registry::{Hive, RegValue, Registry};

const MEMORY_MANAGEMENT: &str = r"SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management";

/// The `PagingFiles` lines. A missing or empty value means no page file; an unreadable one is None.
fn paging_files(reg: &dyn Registry) -> Option<Vec<String>> {
    match reg.get(Hive::Hklm, MEMORY_MANAGEMENT, "PagingFiles") {
        Ok(Some(RegValue::MultiStr(v))) => Some(v),
        Ok(Some(RegValue::Str(s))) | Ok(Some(RegValue::ExpandStr(s))) => Some(if s.trim().is_empty() { vec![] } else { vec![s] }),
        Ok(None) => Some(vec![]),
        _ => None,
    }
}

/// (installed RAM, commit in use, commit limit) in bytes.
#[cfg(windows)]
fn memory() -> Result<(u64, u64, u64), String> {
    use windows_sys::Win32::System::SystemInformation::{GlobalMemoryStatusEx, MEMORYSTATUSEX};
    let mut s: MEMORYSTATUSEX = unsafe { std::mem::zeroed() };
    s.dwLength = std::mem::size_of::<MEMORYSTATUSEX>() as u32;
    // SAFETY: `s` is a zeroed struct with its length set, as the call requires.
    if unsafe { GlobalMemoryStatusEx(&mut s) } == 0 {
        return Err("Windows did not report its memory use.".into());
    }
    // ullTotalPageFile is the commit limit; ullAvailPageFile is what is left of it.
    Ok((s.ullTotalPhys, s.ullTotalPageFile.saturating_sub(s.ullAvailPageFile), s.ullTotalPageFile))
}

#[cfg(not(windows))]
fn memory() -> Result<(u64, u64, u64), String> {
    Err(crate::NOT_WINDOWS.into())
}

pub fn read() -> Result<PageFileView, String> {
    let (ram, used, limit) = memory()?;
    Ok(build(ram, used, limit, paging_files(&crate::winreg_impl::WinRegistry).as_deref()))
}

#[cfg(test)]
mod tests {
    use super::*;
    use pcopti_core::registry::MemoryRegistry;

    #[test]
    fn the_three_setting_shapes_are_read_from_the_registry() {
        let mut r = MemoryRegistry::default();
        assert_eq!(paging_files(&r), Some(vec![]), "no value means no page file");
        r.set(Hive::Hklm, MEMORY_MANAGEMENT, "PagingFiles", &RegValue::MultiStr(vec!["?:\\pagefile.sys".into()])).unwrap();
        assert_eq!(paging_files(&r), Some(vec!["?:\\pagefile.sys".to_string()]));
        r.set(Hive::Hklm, MEMORY_MANAGEMENT, "PagingFiles", &RegValue::MultiStr(vec!["C:\\pagefile.sys 1024 2048".into()])).unwrap();
        assert_eq!(paging_files(&r).unwrap().len(), 1);
    }
}
