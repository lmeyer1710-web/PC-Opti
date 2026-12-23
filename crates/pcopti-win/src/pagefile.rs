//! Reads RAM, commit use and limit (`GlobalMemoryStatusEx`) and the page file setting
//! (`PagingFiles` under Session Manager\Memory Management). Read-only: never changes a setting.

use pcopti_core::pagefile::{build, PageFileView};
use pcopti_core::registry::{Hive, RegValue, Registry};

const MEMORY_MANAGEMENT: &str = r"SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management";

/// The `PagingFiles` lines. Windows keeps the value (empty) when the page file is off, so a value
/// that is missing or unreadable is "unknown" (None), never "off".
fn paging_files(reg: &dyn Registry) -> Option<Vec<String>> {
    match reg.get(Hive::Hklm, MEMORY_MANAGEMENT, "PagingFiles") {
        Ok(Some(RegValue::MultiStr(v))) => Some(v),
        Ok(Some(RegValue::Str(s))) | Ok(Some(RegValue::ExpandStr(s))) => Some(if s.trim().is_empty() { vec![] } else { vec![s] }),
        _ => None,
    }
}

/// (RAM Windows can use, commit in use, commit limit) in bytes. Commit is the system-wide figure
/// from `GetPerformanceInfo`, not the per-process one `GlobalMemoryStatusEx` reports.
#[cfg(windows)]
fn memory() -> Result<(u64, u64, u64), String> {
    use windows_sys::Win32::System::ProcessStatus::{GetPerformanceInfo, PERFORMANCE_INFORMATION};
    use windows_sys::Win32::System::SystemInformation::{GlobalMemoryStatusEx, MEMORYSTATUSEX};
    let mut s: MEMORYSTATUSEX = unsafe { std::mem::zeroed() };
    s.dwLength = std::mem::size_of::<MEMORYSTATUSEX>() as u32;
    // SAFETY: `s` is a zeroed struct with its length set, as the call requires.
    if unsafe { GlobalMemoryStatusEx(&mut s) } == 0 {
        return Err("Windows did not report its memory use.".into());
    }
    let mut p: PERFORMANCE_INFORMATION = unsafe { std::mem::zeroed() };
    p.cb = std::mem::size_of::<PERFORMANCE_INFORMATION>() as u32;
    // SAFETY: `p` is a zeroed struct with `cb` set to its size, as the call requires.
    if unsafe { GetPerformanceInfo(&mut p, p.cb) } == 0 {
        return Err("Windows did not report its commit limit.".into());
    }
    let page = p.PageSize as u64;
    Ok((s.ullTotalPhys, (p.CommitTotal as u64).saturating_mul(page), (p.CommitLimit as u64).saturating_mul(page)))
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
        assert_eq!(paging_files(&r), None, "a missing value is unknown, not 'off'");
        r.set(Hive::Hklm, MEMORY_MANAGEMENT, "PagingFiles", &RegValue::MultiStr(vec![])).unwrap();
        assert_eq!(paging_files(&r), Some(vec![]), "an empty value is how Windows records 'off'");
        r.set(Hive::Hklm, MEMORY_MANAGEMENT, "PagingFiles", &RegValue::MultiStr(vec!["?:\\pagefile.sys".into()])).unwrap();
        assert_eq!(paging_files(&r), Some(vec!["?:\\pagefile.sys".to_string()]));
        r.set(Hive::Hklm, MEMORY_MANAGEMENT, "PagingFiles", &RegValue::MultiStr(vec!["C:\\pagefile.sys 1024 2048".into()])).unwrap();
        assert_eq!(paging_files(&r).unwrap().len(), 1);
    }
}
